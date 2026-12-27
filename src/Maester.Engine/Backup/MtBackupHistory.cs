using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;

namespace Maester.Engine.Backup
{
    /// <summary>The history of one object across the snapshots of a store: its versions, and a line blame.</summary>
    public static class MtBackupHistory
    {
        /// <summary>
        /// Returns the versions of one object (by type and key) across the snapshots of a tenant, oldest first.
        /// </summary>
        /// <param name="store">The store.</param>
        /// <param name="tenantId">The tenant. Null or empty: the store's only tenant (throws when it holds several).</param>
        /// <param name="type">Catalogue type, such as <c>entra/conditional-access-policy</c>.</param>
        /// <param name="key">Object key; null or empty for a singleton.</param>
        /// <param name="upToSnapshotId">Read only the snapshots up to and including this one. Null: all of them.</param>
        /// <remarks>
        /// <para>A version is a run of snapshots that hold the object with the same <c>contentHash</c>, so a change to
        /// a volatile property alone (such as <c>modifiedDateTime</c>) does not start a new version. A content hash
        /// that comes back after another one starts a new version. Two content hashes whose objects differ in no path once
        /// the volatile properties of both envelopes are left out (a property that became volatile between the two
        /// snapshots) are the same version; the version takes the newer hash.</para>
        /// <para>Only snapshots that read the object's type in full (status <c>complete</c> or <c>partial</c>, as
        /// <see cref="MtBackupDiff.IsComparable"/>) say anything about it. In such a snapshot an object that is not
        /// listed was removed: the version before ends, and its <see cref="MtBackupObjectVersion.RemovedInSnapshotId"/>
        /// names that snapshot. A snapshot that did not read the type (a gap, a skipped type, or a manifest that does
        /// not list it), or read it in another <c>scope</c> than the snapshot that last held the object (such as
        /// <c>cloudOnly</c> users after a run that read every user) and does not hold it, neither ends nor extends a version; it is listed in
        /// <see cref="MtBackupObjectHistory.UnreadSnapshotIds"/>. Manifests that cannot be read are left out.</para>
        /// </remarks>
        public static MtBackupObjectHistory GetHistory(MtBackupStore store, string tenantId, string type, string key,
            string upToSnapshotId = null)
        {
            if (store == null) throw new ArgumentNullException(nameof(store));
            if (string.IsNullOrWhiteSpace(type)) throw new ArgumentException("A type is required.", nameof(type));
            string objectKey = key ?? string.Empty;
            string upTo = string.IsNullOrEmpty(upToSnapshotId) ? null : MtBackupStore.ValidateSnapshotId(upToSnapshotId);
            // A snapshot ID names its tenant, so it is enough on its own.
            string tenant = string.IsNullOrEmpty(tenantId) && upTo != null ? upTo.Substring(17) : ResolveTenant(store, tenantId);
            if (upTo != null && !string.Equals(upTo.Substring(17), tenant, StringComparison.Ordinal))
            {
                throw new ArgumentException("Snapshot " + upTo + " is not a snapshot of tenant " + tenant + ".", nameof(upToSnapshotId));
            }

            var versions = new List<MtBackupObjectVersion>();
            var versionSnapshots = new List<List<string>>();
            var unread = new List<string>();
            MtBackupObjectVersion current = null;
            bool removedSinceCurrent = false;
            string lastSeenScope = null;
            string name = null;
            int read = 0;

            foreach (var info in tenant == null ? Array.Empty<MtBackupSnapshotInfo>() : store.ListSnapshots(tenant))
            {
                if (upTo != null && string.CompareOrdinal(info.SnapshotId, upTo) > 0) break;
                if (info.Status == "invalid") continue;

                string status, scope;
                MtBackupStore.ManifestObject found;
                try
                {
                    found = FindObject(store.ReadManifest(info.SnapshotId), type, objectKey, out status, out scope);
                }
                catch (Exception ex) when (ex is IOException || ex is FormatException || ex is InvalidDataException)
                {
                    continue;
                }
                read++;

                if (!MtBackupDiff.IsComparable(status))
                {
                    unread.Add(info.SnapshotId);
                    continue;
                }
                if (found == null)
                {
                    // A snapshot that read the type in another scope (such as cloud-only users after a run that read
                    // them all) says nothing about an object outside that scope: it is unread, not a removal.
                    if (current != null && !removedSinceCurrent && !string.Equals(scope, lastSeenScope, StringComparison.Ordinal))
                    {
                        unread.Add(info.SnapshotId);
                        continue;
                    }
                    if (current != null && !removedSinceCurrent)
                    {
                        current.RemovedInSnapshotId = info.SnapshotId;
                        removedSinceCurrent = true;
                    }
                    continue;
                }

                if (found.Name != null) name = found.Name;
                lastSeenScope = scope;
                // Hashes that differ only because a property became volatile between the two snapshots (the
                // catalogue grew its volatile list) are the same version: the objects differ in no compared path.
                string[] changedPaths = null;
                if (current != null && !removedSinceCurrent &&
                    !string.Equals(current.ContentHash, found.ContentHash, StringComparison.Ordinal))
                {
                    changedPaths = MtBackupDiff.ChangedPaths(store.ReadObject(current.LastSha256), store.ReadObject(found.Sha256));
                    if (changedPaths.Length == 0) current.ContentHash = found.ContentHash;
                }
                if (current != null && !removedSinceCurrent &&
                    string.Equals(current.ContentHash, found.ContentHash, StringComparison.Ordinal))
                {
                    current.LastSnapshotId = info.SnapshotId;
                    current.LastSha256 = found.Sha256;
                    current.SnapshotCount++;
                    if (found.Name != null) current.Name = found.Name;
                    versionSnapshots[versionSnapshots.Count - 1].Add(info.SnapshotId);
                    continue;
                }

                var next = new MtBackupObjectVersion
                {
                    Version = versions.Count + 1,
                    ContentHash = found.ContentHash,
                    Name = found.Name,
                    FirstSnapshotId = info.SnapshotId,
                    LastSnapshotId = info.SnapshotId,
                    SnapshotCount = 1,
                    FirstSha256 = found.Sha256,
                    LastSha256 = found.Sha256,
                };
                if (current == null || removedSinceCurrent)
                {
                    next.Change = MtBackupChangeKind.Added;
                    next.Paths = Array.Empty<string>();
                }
                else
                {
                    next.Change = MtBackupChangeKind.Changed;
                    next.Paths = changedPaths;
                }
                versions.Add(next);
                versionSnapshots.Add(new List<string> { info.SnapshotId });
                current = next;
                removedSinceCurrent = false;
            }

            for (int i = 0; i < versions.Count; i++) versions[i].SnapshotIds = versionSnapshots[i].ToArray();
            return new MtBackupObjectHistory
            {
                TenantId = tenant,
                Type = type,
                Key = objectKey,
                Name = name,
                Versions = versions.ToArray(),
                UnreadSnapshotIds = unread.ToArray(),
                SnapshotCount = read,
            };
        }

        /// <summary>
        /// Returns each line of an object's pretty-printed JSON with the snapshot where it last changed.
        /// </summary>
        /// <param name="store">The store.</param>
        /// <param name="tenantId">The tenant. Null or empty: the store's only tenant.</param>
        /// <param name="type">Catalogue type.</param>
        /// <param name="key">Object key; null or empty for a singleton.</param>
        /// <param name="atSnapshotId">Blame the object as it was in this snapshot. Null: the newest snapshot that holds it.</param>
        /// <returns>
        /// The lines, in order. Empty when no snapshot holds the object, or when <paramref name="atSnapshotId"/> is given
        /// and that snapshot does not hold it (it was removed, the snapshot did not read the type, or there is no such snapshot).
        /// </returns>
        /// <remarks>See <see cref="Blame(MtBackupStore, MtBackupObjectHistory)"/>.</remarks>
        public static MtBackupBlameLine[] Blame(MtBackupStore store, string tenantId, string type, string key, string atSnapshotId = null)
        {
            var history = GetHistory(store, tenantId, type, key, atSnapshotId);
            if (history.Versions.Length == 0) return Array.Empty<MtBackupBlameLine>();
            var last = history.Versions[history.Versions.Length - 1];
            // A snapshot asked for must hold the object itself: not when it was removed by then, when that snapshot did
            // not read its type, or when there is no such snapshot. Blame never stands in older text for unknown state.
            if (!string.IsNullOrEmpty(atSnapshotId) && !string.Equals(last.LastSnapshotId, atSnapshotId, StringComparison.Ordinal))
            {
                return Array.Empty<MtBackupBlameLine>();
            }
            return Blame(store, history);
        }

        /// <summary>
        /// Returns each line of the newest version's pretty-printed JSON with the version, and the snapshot, where the
        /// line last changed.
        /// </summary>
        /// <remarks>
        /// <para>The text of each version is the stored object in canonical form (keys sorted, 2-space indent) without
        /// its volatile properties: those named in any version's <c>$maester.volatile</c>. It is the text the content
        /// hash is computed from, so two versions always differ in at least one line.</para>
        /// <para>Lines are carried from one version to the next by a line diff (Myers): a line that the diff keeps
        /// keeps the snapshot it came from, and every other line takes the first snapshot of the version that wrote
        /// it. A version that follows a removal starts afresh: all its lines take its own first snapshot. As with any
        /// line blame of JSON, adding an element to a list also changes the line before it, which gains a comma.</para>
        /// </remarks>
        public static MtBackupBlameLine[] Blame(MtBackupStore store, MtBackupObjectHistory history)
        {
            if (store == null) throw new ArgumentNullException(nameof(store));
            if (history == null) throw new ArgumentNullException(nameof(history));
            var versions = history.Versions ?? Array.Empty<MtBackupObjectVersion>();
            if (versions.Length == 0) return Array.Empty<MtBackupBlameLine>();

            // Read each version's object once, and leave out every volatile property any of them names, so a change
            // to the volatile list between versions does not show as changed lines.
            var objects = new string[versions.Length];
            var volatileNames = new SortedSet<string>(StringComparer.OrdinalIgnoreCase);
            for (int i = 0; i < versions.Length; i++)
            {
                using (var doc = MtBackupJson.Parse(store.ReadObject(versions[i].LastSha256)))
                {
                    var root = doc.RootElement;
                    JsonElement obj, meta, vol;
                    objects[i] = root.ValueKind == JsonValueKind.Object && root.TryGetProperty("object", out obj) ? obj.GetRawText() : root.GetRawText();
                    if (root.ValueKind == JsonValueKind.Object && root.TryGetProperty("$maester", out meta) &&
                        meta.ValueKind == JsonValueKind.Object && meta.TryGetProperty("volatile", out vol) && vol.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var v in vol.EnumerateArray())
                        {
                            if (v.ValueKind == JsonValueKind.String && !string.IsNullOrEmpty(v.GetString())) volatileNames.Add(v.GetString());
                        }
                    }
                }
            }
            var skip = new string[volatileNames.Count];
            volatileNames.CopyTo(skip);

            string[] lines = null;
            int[] origin = null;
            for (int i = 0; i < versions.Length; i++)
            {
                string[] next = SplitLines(MtBackupJson.CanonicalizeWithout(objects[i], skip));
                var nextOrigin = new int[next.Length];
                for (int n = 0; n < nextOrigin.Length; n++) nextOrigin[n] = i;
                bool afresh = lines == null || versions[i - 1].RemovedInSnapshotId != null;
                if (!afresh)
                {
                    foreach (var match in MatchLines(lines, next)) nextOrigin[match.Value] = origin[match.Key];
                }
                lines = next;
                origin = nextOrigin;
            }

            var result = new MtBackupBlameLine[lines.Length];
            for (int n = 0; n < lines.Length; n++)
            {
                var v = versions[origin[n]];
                result[n] = new MtBackupBlameLine { LineNumber = n + 1, Text = lines[n], Version = v.Version, SnapshotId = v.FirstSnapshotId };
            }
            return result;
        }

        /// <summary>
        /// The lines of two texts that a shortest edit script keeps, as (index in <paramref name="a"/>, index in
        /// <paramref name="b"/>) pairs in order. Myers' O((N+M)D) algorithm in its linear-space form (divide and
        /// conquer on the middle snake), so memory stays proportional to the number of lines however many differ.
        /// </summary>
        internal static List<KeyValuePair<int, int>> MatchLines(string[] a, string[] b)
        {
            var matches = new List<KeyValuePair<int, int>>();
            if (a == null || b == null) return matches;
            int size = a.Length + b.Length + 3;
            var forward = new int[size];
            var backward = new int[size];
            MatchRange(a, 0, a.Length, b, 0, b.Length, matches, forward, backward);
            return matches;
        }

        private static void MatchRange(string[] a, int aLo, int aHi, string[] b, int bLo, int bHi,
            List<KeyValuePair<int, int>> matches, int[] forward, int[] backward)
        {
            while (aLo < aHi && bLo < bHi && string.Equals(a[aLo], b[bLo], StringComparison.Ordinal))
            {
                matches.Add(new KeyValuePair<int, int>(aLo, bLo));
                aLo++; bLo++;
            }
            int aEnd = aHi, bEnd = bHi;
            while (aEnd > aLo && bEnd > bLo && string.Equals(a[aEnd - 1], b[bEnd - 1], StringComparison.Ordinal)) { aEnd--; bEnd--; }

            if (aLo < aEnd && bLo < bEnd)
            {
                // The first lines differ, so the edit distance is at least 1 and both halves are smaller than this range.
                int x, y, u, v;
                MiddleSnake(a, aLo, aEnd, b, bLo, bEnd, forward, backward, out x, out y, out u, out v);
                MatchRange(a, aLo, x, b, bLo, y, matches, forward, backward);
                for (int i = x, j = y; i < u; i++, j++) matches.Add(new KeyValuePair<int, int>(i, j));
                MatchRange(a, u, aEnd, b, v, bEnd, matches, forward, backward);
            }

            for (int i = aEnd, j = bEnd; i < aHi; i++, j++) matches.Add(new KeyValuePair<int, int>(i, j));
        }

        /// <summary>
        /// Finds the middle snake of an optimal edit path between a[aLo..aHi) and b[bLo..bHi) (Myers 1986, section 4b):
        /// the diagonal run from (x, y) to (u, v), in absolute indexes, where the forward and backward searches meet.
        /// </summary>
        private static void MiddleSnake(string[] a, int aLo, int aHi, string[] b, int bLo, int bHi, int[] vf, int[] vb,
            out int x, out int y, out int u, out int v)
        {
            int n = aHi - aLo, m = bHi - bLo;
            int delta = n - m;
            bool odd = (delta & 1) != 0;
            int max = (n + m + 1) / 2;
            int offset = max + 1;
            vf[offset + 1] = 0;
            vb[offset + 1] = 0;

            for (int d = 0; d <= max; d++)
            {
                for (int k = -d; k <= d; k += 2)
                {
                    int px = (k == -d || (k != d && vf[offset + k - 1] < vf[offset + k + 1])) ? vf[offset + k + 1] : vf[offset + k - 1] + 1;
                    int py = px - k;
                    int sx = px, sy = py;
                    while (px < n && py < m && string.Equals(a[aLo + px], b[bLo + py], StringComparison.Ordinal)) { px++; py++; }
                    vf[offset + k] = px;
                    int back = delta - k;
                    if (odd && back >= -(d - 1) && back <= d - 1 && px + vb[offset + back] >= n)
                    {
                        x = aLo + sx; y = bLo + sy; u = aLo + px; v = bLo + py;
                        return;
                    }
                }
                for (int k = -d; k <= d; k += 2)
                {
                    int px = (k == -d || (k != d && vb[offset + k - 1] < vb[offset + k + 1])) ? vb[offset + k + 1] : vb[offset + k - 1] + 1;
                    int py = px - k;
                    int sx = px, sy = py;
                    while (px < n && py < m && string.Equals(a[aHi - 1 - px], b[bHi - 1 - py], StringComparison.Ordinal)) { px++; py++; }
                    vb[offset + k] = px;
                    int ahead = delta - k;
                    if (!odd && ahead >= -d && ahead <= d && px + vf[offset + ahead] >= n)
                    {
                        x = aHi - px; y = bHi - py; u = aHi - sx; v = bHi - sy;
                        return;
                    }
                }
            }
            throw new InvalidOperationException("The line diff found no middle snake.");
        }

        private static string[] SplitLines(string canonical)
        {
            string text = canonical.EndsWith("\n", StringComparison.Ordinal) ? canonical.Substring(0, canonical.Length - 1) : canonical;
            return text.Split('\n');
        }

        private static string ResolveTenant(MtBackupStore store, string tenantId)
        {
            if (!string.IsNullOrEmpty(tenantId)) return MtBackupStore.NormalizeTenantId(tenantId);
            string only = null;
            foreach (var info in store.ListSnapshots())
            {
                if (only == null) only = info.TenantId;
                else if (!string.Equals(only, info.TenantId, StringComparison.Ordinal))
                {
                    throw new ArgumentException("The store holds snapshots of several tenants; name one.", nameof(tenantId));
                }
            }
            return only;
        }

        /// <summary>The type's status in a manifest (<c>absent</c> when not listed) and the object with the key, or null.</summary>
        private static MtBackupStore.ManifestObject FindObject(string manifestJson, string type, string key, out string status, out string scope)
        {
            status = MtBackupDiff.AbsentStatus;
            scope = string.Empty;
            using (var doc = MtBackupJson.Parse(manifestJson))
            {
                JsonElement types;
                if (!doc.RootElement.TryGetProperty("types", out types) || types.ValueKind != JsonValueKind.Array) return null;
                foreach (var t in types.EnumerateArray())
                {
                    if (t.ValueKind != JsonValueKind.Object || !string.Equals(MtBackupStore.GetString(t, "type"), type, StringComparison.Ordinal)) continue;
                    status = MtBackupStore.GetString(t, "status") ?? "unknown";
                    scope = MtBackupStore.GetString(t, "scope") ?? string.Empty;
                    JsonElement objects;
                    if (!t.TryGetProperty("objects", out objects) || objects.ValueKind != JsonValueKind.Array) return null;
                    foreach (var o in objects.EnumerateArray())
                    {
                        if (o.ValueKind != JsonValueKind.Object) continue;
                        if (!string.Equals(MtBackupStore.GetString(o, "key") ?? string.Empty, key, StringComparison.Ordinal)) continue;
                        return new MtBackupStore.ManifestObject
                        {
                            Type = type,
                            Key = key,
                            Name = MtBackupStore.GetString(o, "name"),
                            Sha256 = MtBackupStore.GetString(o, "sha256"),
                            ContentHash = MtBackupStore.GetString(o, "contentHash"),
                        };
                    }
                    return null;
                }
                return null;
            }
        }
    }
}
