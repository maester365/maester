using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Maester.Engine.Backup
{
    /// <summary>Compares two snapshots of a store.</summary>
    public static class MtBackupDiff
    {
        private static readonly Regex PlainName = new Regex("^[A-Za-z_$][A-Za-z0-9_$]*$", RegexOptions.CultureInvariant, MtBackupJson.RegexTimeout);

        /// <summary>
        /// Returns the differences between two snapshots, ordered by type and key (ordinal).
        /// </summary>
        /// <remarks>
        /// <para>Objects are matched by (type, key); a singleton's key is empty. An object only in
        /// <paramref name="toSnapshotId"/> is <c>Added</c>, one only in <paramref name="fromSnapshotId"/> is
        /// <c>Removed</c>, and one in both whose <c>contentHash</c> differs is <c>Changed</c>. Objects whose
        /// content hashes are equal are not reported, even when their volatile properties differ. Neither is an object whose
        /// hashes differ but whose objects differ in no path once both envelopes' volatile properties are left out (a
        /// property that became volatile between the two snapshots).</para>
        /// <para>For a Changed object both stored envelopes are read and their <c>object</c> values compared,
        /// leaving out the properties (dotted paths through objects) named in either envelope's <c>$maester.volatile</c>.
        /// <c>Paths</c> lists every place where the values differ:</para>
        /// <list type="bullet">
        /// <item>a property present on one side only, or whose values differ in kind or value, gives the path
        /// of that property (<c>conditions.users.includeUsers</c>); objects on both sides are compared
        /// property by property;</item>
        /// <item>arrays are compared by position: each differing element gives its own path
        /// (<c>conditions.users.includeUsers[2]</c>), and each element beyond the shorter array's length
        /// gives its index, so an insertion at the front reports every later position;</item>
        /// <item>a property name that is not a plain identifier is written in brackets as a JSON string
        /// (<c>["@odata.type"]</c>); a difference at the root (the objects are of different kinds) is
        /// <c>$</c>.</item>
        /// </list>
        /// <para>Numbers compare by their stored token text. Paths are returned in ordinal order without
        /// duplicates. A manifest that lists the same (type, key), or the same type, twice is rejected.</para>
        /// <para>Only the objects of a type whose status is <c>complete</c> or <c>partial</c> in both manifests
        /// are compared (<see cref="IsComparable"/>): a partial type's list read succeeded and only child reads
        /// failed, so its object list is whole and an object missing from it was removed. A type with any other
        /// status on either side (<c>failed</c>, <c>forbidden</c>, <c>notLicensed</c>, <c>skipped</c>, or
        /// <c>absent</c> when a manifest does not list it) gives one <c>NotCompared</c> change with an empty key,
        /// the two statuses in <c>FromStatus</c> and <c>ToStatus</c> and <c>Detail</c> such as
        /// <c>complete &#8594; forbidden</c>, instead of reporting every object as Added or Removed. No row is
        /// given when neither snapshot read the type (skipped or absent on both sides) or its status is the same in both
        /// (an unchanged gap is listed in each snapshot's gaps, not as a change).</para>
        /// </remarks>
        public static MtBackupChange[] Compare(MtBackupStore store, string fromSnapshotId, string toSnapshotId)
        {
            if (store == null) throw new ArgumentNullException(nameof(store));
            var fromSnapshot = ReadSnapshot(store, fromSnapshotId);
            var toSnapshot = ReadSnapshot(store, toSnapshotId);
            var from = fromSnapshot.Entries;
            var to = toSnapshot.Entries;

            var changes = new List<MtBackupChange>();

            // Types that were not read in full in both snapshots: one NotCompared row each (or none, when
            // neither snapshot holds data for the type and nothing about it changed), and their objects are left out.
            var types = new SortedSet<string>(StringComparer.Ordinal);
            types.UnionWith(fromSnapshot.Statuses.Keys);
            types.UnionWith(toSnapshot.Statuses.Keys);
            var notCompared = new HashSet<string>(StringComparer.Ordinal);
            foreach (string type in types)
            {
                string fromStatus = StatusOf(fromSnapshot, type);
                string toStatus = StatusOf(toSnapshot, type);
                if (IsComparable(fromStatus) && IsComparable(toStatus)) continue;
                notCompared.Add(type);
                if (IsQuiet(fromStatus, toStatus)) continue;
                changes.Add(new MtBackupChange
                {
                    Type = type, Key = string.Empty, Name = null,
                    Change = MtBackupChangeKind.NotCompared, Paths = Array.Empty<string>(),
                    FromStatus = fromStatus, ToStatus = toStatus,
                    Detail = fromStatus + " \u2192 " + toStatus,
                });
            }

            foreach (var pair in from)
            {
                if (notCompared.Contains(pair.Value.Type ?? string.Empty)) continue;
                MtBackupStore.ManifestObject later;
                if (!to.TryGetValue(pair.Key, out later))
                {
                    changes.Add(new MtBackupChange
                    {
                        Type = pair.Value.Type, Key = pair.Value.Key, Name = pair.Value.Name,
                        Change = MtBackupChangeKind.Removed, Paths = Array.Empty<string>(),
                        FromStatus = StatusOf(fromSnapshot, pair.Value.Type), ToStatus = StatusOf(toSnapshot, pair.Value.Type),
                        FromSha256 = pair.Value.Sha256,
                    });
                    continue;
                }
                if (string.Equals(pair.Value.ContentHash, later.ContentHash, StringComparison.Ordinal)) continue;
                // Hashes can differ with no compared path differing: a property became volatile between the two
                // snapshots (the catalogue grew its volatile list). That is not a change.
                string[] paths = ChangedPaths(store.ReadObject(pair.Value.Sha256), store.ReadObject(later.Sha256));
                if (paths.Length == 0) continue;
                changes.Add(new MtBackupChange
                {
                    Type = later.Type, Key = later.Key, Name = later.Name ?? pair.Value.Name,
                    Change = MtBackupChangeKind.Changed,
                    Paths = paths,
                    FromStatus = StatusOf(fromSnapshot, later.Type), ToStatus = StatusOf(toSnapshot, later.Type),
                    FromSha256 = pair.Value.Sha256, ToSha256 = later.Sha256,
                });
            }
            foreach (var pair in to)
            {
                if (notCompared.Contains(pair.Value.Type ?? string.Empty)) continue;
                if (from.ContainsKey(pair.Key)) continue;
                changes.Add(new MtBackupChange
                {
                    Type = pair.Value.Type, Key = pair.Value.Key, Name = pair.Value.Name,
                    Change = MtBackupChangeKind.Added, Paths = Array.Empty<string>(),
                    FromStatus = StatusOf(fromSnapshot, pair.Value.Type), ToStatus = StatusOf(toSnapshot, pair.Value.Type),
                    ToSha256 = pair.Value.Sha256,
                });
            }

            changes.Sort((a, b) =>
            {
                int c = string.CompareOrdinal(a.Type, b.Type);
                return c != 0 ? c : string.CompareOrdinal(a.Key, b.Key);
            });
            return changes.ToArray();
        }

        /// <summary>Status of a type that a manifest does not list.</summary>
        public const string AbsentStatus = "absent";

        /// <summary>
        /// True when a type with this manifest status was read in full: its list read succeeded, so every
        /// object it has is in the snapshot (<c>complete</c>, or <c>partial</c>, where only child reads failed
        /// or an object without a key was left out).
        /// </summary>
        public static bool IsComparable(string status)
        {
            return string.Equals(status, "complete", StringComparison.Ordinal) ||
                string.Equals(status, "partial", StringComparison.Ordinal);
        }

        /// <summary>
        /// True when a type that is not compared needs no row: neither snapshot read it (skipped or absent on
        /// both sides), or it has the same status in both (the same gap is not a change).
        /// </summary>
        private static bool IsQuiet(string fromStatus, string toStatus)
        {
            bool fromNone = fromStatus == "skipped" || fromStatus == AbsentStatus;
            bool toNone = toStatus == "skipped" || toStatus == AbsentStatus;
            if (fromNone && toNone) return true;
            // The same gap in both (forbidden, failed, notLicensed) is not a change; the snapshot's gaps list it.
            return string.Equals(fromStatus, toStatus, StringComparison.Ordinal);
        }

        private static string StatusOf(Snapshot snapshot, string type)
        {
            string status;
            return snapshot.Statuses.TryGetValue(type ?? string.Empty, out status) ? status : AbsentStatus;
        }

        /// <summary>
        /// JSON paths of the values that differ between the <c>object</c> of two envelopes, leaving out the
        /// properties (dotted paths) either envelope names as volatile. See <see cref="Compare"/>.
        /// </summary>
        public static string[] ChangedPaths(string fromEnvelopeJson, string toEnvelopeJson)
        {
            using (var a = MtBackupJson.Parse(fromEnvelopeJson))
            using (var b = MtBackupJson.Parse(toEnvelopeJson))
            {
                var skip = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                AddVolatile(a.RootElement, skip);
                AddVolatile(b.RootElement, skip);
                JsonElement left = ObjectOf(a.RootElement);
                JsonElement right = ObjectOf(b.RootElement);

                var paths = new SortedSet<string>(StringComparer.Ordinal);
                if (left.ValueKind == JsonValueKind.Object && right.ValueKind == JsonValueKind.Object)
                {
                    CompareObjects(left, right, string.Empty, paths, skip);
                }
                else
                {
                    CompareValues(left, right, string.Empty, paths, null);
                }
                var result = new string[paths.Count];
                paths.CopyTo(result);
                return result;
            }
        }

        private sealed class Snapshot
        {
            public readonly Dictionary<string, MtBackupStore.ManifestObject> Entries =
                new Dictionary<string, MtBackupStore.ManifestObject>(StringComparer.Ordinal);

            public readonly Dictionary<string, string> Statuses = new Dictionary<string, string>(StringComparer.Ordinal);
        }

        private static Snapshot ReadSnapshot(MtBackupStore store, string snapshotId)
        {
            var snapshot = new Snapshot();
            using (var doc = MtBackupJson.Parse(store.ReadManifest(snapshotId)))
            {
                JsonElement types;
                if (doc.RootElement.TryGetProperty("types", out types) && types.ValueKind == JsonValueKind.Array)
                {
                    foreach (var t in types.EnumerateArray())
                    {
                        string type = MtBackupStore.GetString(t, "type");
                        if (type == null) continue;
                        if (snapshot.Statuses.ContainsKey(type))
                        {
                            throw new InvalidDataException("Snapshot " + snapshotId + " lists type " + type + " twice.");
                        }
                        // A type record without a status is from no known writer: it is not compared.
                        snapshot.Statuses.Add(type, MtBackupStore.GetString(t, "status") ?? "unknown");
                    }
                }
                foreach (var o in MtBackupStore.EnumerateManifestObjects(doc.RootElement))
                {
                    string id = o.Type + "\n" + o.Key;
                    if (snapshot.Entries.ContainsKey(id))
                    {
                        throw new InvalidDataException("Snapshot " + snapshotId + " lists " + o.Type + " '" + o.Key + "' twice.");
                    }
                    snapshot.Entries.Add(id, o);
                }
            }
            return snapshot;
        }

        private static void AddVolatile(JsonElement envelope, HashSet<string> skip)
        {
            JsonElement meta, vol;
            if (envelope.ValueKind == JsonValueKind.Object && envelope.TryGetProperty("$maester", out meta) &&
                meta.ValueKind == JsonValueKind.Object && meta.TryGetProperty("volatile", out vol) && vol.ValueKind == JsonValueKind.Array)
            {
                foreach (var v in vol.EnumerateArray())
                {
                    if (v.ValueKind == JsonValueKind.String) skip.Add(v.GetString());
                }
            }
        }

        private static JsonElement ObjectOf(JsonElement envelope)
        {
            JsonElement o;
            if (envelope.ValueKind == JsonValueKind.Object && envelope.TryGetProperty("object", out o)) return o;
            return envelope;
        }

        private static void CompareValues(JsonElement a, JsonElement b, string path, SortedSet<string> paths, HashSet<string> skip)
        {
            if (a.ValueKind == JsonValueKind.Object && b.ValueKind == JsonValueKind.Object)
            {
                CompareObjects(a, b, path, paths, skip);
                return;
            }
            if (a.ValueKind == JsonValueKind.Array && b.ValueKind == JsonValueKind.Array)
            {
                int la = a.GetArrayLength(), lb = b.GetArrayLength();
                int max = Math.Max(la, lb);
                for (int i = 0; i < max; i++)
                {
                    string p = path + "[" + i + "]";
                    if (i >= la || i >= lb) { paths.Add(p); continue; }
                    CompareValues(a[i], b[i], p, paths, null);
                }
                return;
            }
            if (!SameScalar(a, b)) paths.Add(path.Length == 0 ? "$" : path);
        }

        private static void CompareObjects(JsonElement a, JsonElement b, string path, SortedSet<string> paths, HashSet<string> skip)
        {
            var left = new Dictionary<string, JsonElement>(StringComparer.Ordinal);
            foreach (var p in a.EnumerateObject()) left[p.Name] = p.Value;
            var right = new Dictionary<string, JsonElement>(StringComparer.Ordinal);
            foreach (var p in b.EnumerateObject()) right[p.Name] = p.Value;

            foreach (var kv in left)
            {
                string p = Append(path, kv.Key);
                if (skip != null && skip.Contains(p)) continue;
                JsonElement other;
                if (!right.TryGetValue(kv.Key, out other)) { paths.Add(p); continue; }
                CompareValues(kv.Value, other, p, paths, skip);
            }
            foreach (var kv in right)
            {
                if (skip != null && skip.Contains(Append(path, kv.Key))) continue;
                if (!left.ContainsKey(kv.Key)) paths.Add(Append(path, kv.Key));
            }
        }

        private static bool SameScalar(JsonElement a, JsonElement b)
        {
            if (a.ValueKind != b.ValueKind) return false;
            switch (a.ValueKind)
            {
                case JsonValueKind.String: return string.Equals(a.GetString(), b.GetString(), StringComparison.Ordinal);
                case JsonValueKind.Number: return string.Equals(a.GetRawText(), b.GetRawText(), StringComparison.Ordinal);
                default: return true; // true, false, null
            }
        }

        private static string Append(string path, string name)
        {
            if (PlainName.IsMatch(name)) return path.Length == 0 ? name : path + "." + name;
            var sb = new StringBuilder(path);
            sb.Append('[');
            MtBackupJson.WriteString(sb, name);
            sb.Append(']');
            return sb.ToString();
        }
    }
}
