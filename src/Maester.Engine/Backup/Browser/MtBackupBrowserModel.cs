using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Text.Json;

namespace Maester.Engine.Backup.Browser
{
    /// <summary>A type in one backup: its status (complete, partial, forbidden...) and how many objects it holds.</summary>
    public sealed class MtBrowserTypeRow
    {
        public string Type { get; set; }
        public string Status { get; set; }
        public int Count { get; set; }

        /// <summary>The type's service, the part before the first slash (entra, intune...).</summary>
        public string Service { get { int i = Type.IndexOf('/'); return i > 0 ? Type.Substring(0, i) : Type; } }

        /// <summary>True when the type was not read in full (anything but complete or partial).</summary>
        public bool IsGap { get { return !MtBackupDiff.IsComparable(Status); } }

        /// <summary>Why the type was not read, as the backup recorded it (the service's error), or null.</summary>
        public string GapDetail { get; set; }

        /// <summary>Objects of the type whose own reads (a child, such as a policy's assignments) failed: key, then why.</summary>
        public Dictionary<string, string> ObjectGaps { get; } = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    }

    /// <summary>What a backup recorded about an object besides its JSON: where it was read from and how it is stored.</summary>
    public sealed class MtBrowserObjectInfo
    {
        public string Type { get; set; }
        public string Key { get; set; }
        public string Name { get; set; }

        /// <summary>The Graph version the object was read with (v1.0 or beta).</summary>
        public string ApiVersion { get; set; }

        /// <summary>The path the object was read from, as the backup recorded it (/identity/conditionalAccess/policies).</summary>
        public string Source { get; set; }

        /// <summary>The address it was read from: the Graph URL for a Graph path, else the source as recorded.</summary>
        public string Url
        {
            get
            {
                if (string.IsNullOrEmpty(Source)) return null;
                if (Source.StartsWith("http", StringComparison.OrdinalIgnoreCase)) return Source;
                if (!Source.StartsWith("/", StringComparison.Ordinal)) return Source;
                return "https://graph.microsoft.com/" + (string.IsNullOrEmpty(ApiVersion) ? "v1.0" : ApiVersion) + Source;
            }
        }

        /// <summary>The hash of the object without its volatile properties: two backups with the same hash hold the same settings.</summary>
        public string ContentHash { get; set; }

        /// <summary>The SHA-256 of the stored file, its name in the store.</summary>
        public string Sha256 { get; set; }

        /// <summary>The properties that change on their own (timestamps), left out of comparisons.</summary>
        public List<string> Volatile { get; } = new List<string>();
    }

    /// <summary>An object in one backup.</summary>
    public sealed class MtBrowserObjectRow
    {
        public string Type { get; set; }
        public string Key { get; set; }
        public string Name { get; set; }
        public string Sha256 { get; set; }
        public string ContentHash { get; set; }

        /// <summary>The name, or the key when the object has no name.</summary>
        public string Label { get { return string.IsNullOrEmpty(Name) ? (string.IsNullOrEmpty(Key) ? "(singleton)" : Key) : Name; } }
    }

    /// <summary>One line of an object's pretty-printed JSON.</summary>
    public sealed class MtBrowserJsonLine
    {
        public string Text { get; set; }

        /// <summary>The dotted property path of the value on this line, without array indexes (conditions.users.excludeUsers).</summary>
        public string Path { get; set; }

        /// <summary>True when the line belongs to a volatile property (createdDateTime and the like).</summary>
        public bool Volatile { get; set; }
    }

    public enum MtBrowserDiffKind { Same, Added, Removed }

    /// <summary>One line of a line diff of two objects' JSON.</summary>
    public sealed class MtBrowserDiffLine
    {
        public MtBrowserDiffKind Kind { get; set; }
        public string Text { get; set; }
        public bool Volatile { get; set; }
    }

    /// <summary>A run of consecutive backups in which an object had the same content hash.</summary>
    public sealed class MtBrowserVersion
    {
        public int Version { get; set; }
        public string ContentHash { get; set; }
        public string Sha256 { get; set; }
        public string FirstSnapshotId { get; set; }
        public string LastSnapshotId { get; set; }
        public DateTime First { get; set; }
        public DateTime Last { get; set; }
        public int BackupCount { get; set; }

        /// <summary>The paths that changed from the version before (none for the first version, or after a removal).</summary>
        public string[] Paths { get; set; }

        /// <summary>The backup in which the object was found removed after this version, or null.</summary>
        public string RemovedInSnapshotId { get; set; }
    }

    /// <summary>A JSON line with the backup in which it last changed.</summary>
    public sealed class MtBrowserBlameLine
    {
        public string Text { get; set; }
        public int Version { get; set; }
        public string SnapshotId { get; set; }
        public DateTime Timestamp { get; set; }
    }

    /// <summary>
    /// The data behind Show-MtBackup: the backups of one tenant, the types and objects of a backup, an object's JSON,
    /// a comparison of two backups, and an object's versions and line blame. It reads the store only, never a tenant,
    /// and has no console code, so tests drive it directly.
    /// </summary>
    public sealed class MtBackupBrowserModel
    {
        private readonly MtBackupStore _store;
        private readonly Dictionary<string, SnapshotData> _snapshots = new Dictionary<string, SnapshotData>(StringComparer.Ordinal);
        private readonly Dictionary<string, string> _objects = new Dictionary<string, string>(StringComparer.Ordinal);
        private readonly Dictionary<string, MtBackupObjectHistory> _histories = new Dictionary<string, MtBackupObjectHistory>(StringComparer.Ordinal);

        public MtBackupBrowserModel(MtBackupStore store, string tenantId)
        {
            if (store == null) throw new ArgumentNullException(nameof(store));
            _store = store;
            var list = store.ListSnapshots(tenantId);
            Array.Sort(list, (a, b) => string.CompareOrdinal(b.SnapshotId, a.SnapshotId));
            Snapshots = list;
            TenantId = list.Length > 0 ? list[0].TenantId : tenantId;
        }

        public string TenantId { get; private set; }

        /// <summary>The store the backups are read from.</summary>
        public MtBackupStore Store { get { return _store; } }

        /// <summary>The tenant's backups, newest first.</summary>
        public MtBackupSnapshotInfo[] Snapshots { get; private set; }

        /// <summary>
        /// The types of a backup, sorted by type. Without <paramref name="includeEmpty"/>, only types that hold objects
        /// or are gaps (not read in full) are listed: types the backup skipped and types the tenant has none of are left out.
        /// </summary>
        public List<MtBrowserTypeRow> GetTypes(string snapshotId, bool includeEmpty)
        {
            var rows = new List<MtBrowserTypeRow>();
            foreach (var t in Load(snapshotId).Types)
            {
                if (!includeEmpty && (t.Status == "skipped" || (t.Count == 0 && !t.IsGap))) continue;
                rows.Add(t);
            }
            return rows;
        }

        /// <summary>
        /// The tenant's name and default domain, from the newest backup that holds its organization object
        /// (entra/organization); null when no backup does.
        /// </summary>
        public string TenantName { get { FindTenantName(); return _tenantName; } }

        /// <summary>The tenant's default verified domain, such as contoso.onmicrosoft.com; null when no backup holds it.</summary>
        public string TenantDomain { get { FindTenantName(); return _tenantDomain; } }

        private bool _tenantNameRead;
        private string _tenantName, _tenantDomain;

        private void FindTenantName()
        {
            if (_tenantNameRead) return;
            _tenantNameRead = true;
            foreach (var snapshot in Snapshots)
            {
                var org = GetObjects(snapshot.SnapshotId, "entra/organization");
                if (org.Count == 0) continue;
                _tenantName = string.IsNullOrEmpty(org[0].Name) ? null : org[0].Name;
                try
                {
                    using (var doc = MtBackupJson.Parse(ReadEnvelope(org[0].Sha256)))
                    {
                        JsonElement obj, domains;
                        if (doc.RootElement.TryGetProperty("object", out obj) && obj.ValueKind == JsonValueKind.Object &&
                            obj.TryGetProperty("verifiedDomains", out domains) && domains.ValueKind == JsonValueKind.Array)
                        {
                            foreach (var d in domains.EnumerateArray())
                            {
                                JsonElement isDefault, name;
                                if (d.ValueKind == JsonValueKind.Object && d.TryGetProperty("isDefault", out isDefault) && isDefault.ValueKind == JsonValueKind.True &&
                                    d.TryGetProperty("name", out name) && name.ValueKind == JsonValueKind.String)
                                {
                                    _tenantDomain = name.GetString();
                                    break;
                                }
                            }
                        }
                    }
                }
                catch (JsonException)
                {
                    // An envelope that does not parse leaves the domain unknown; the name from the manifest still shows.
                }
                catch (System.IO.IOException)
                {
                    // An envelope missing from the store leaves the domain unknown.
                }
                return;
            }
        }

        /// <summary>The objects of one type in a backup, sorted by name then key.</summary>
        public List<MtBrowserObjectRow> GetObjects(string snapshotId, string type)
        {
            List<MtBrowserObjectRow> rows;
            if (!Load(snapshotId).Objects.TryGetValue(type ?? string.Empty, out rows)) return new List<MtBrowserObjectRow>();
            return rows;
        }

        /// <summary>
        /// The stored envelope of an object, read from the store without keeping it. Safe to call from another thread
        /// (search reads every object of a type this way, which would not fit in the cache).
        /// </summary>
        public string ReadEnvelopeUncached(string sha256)
        {
            return string.IsNullOrEmpty(sha256) ? null : _store.ReadObject(sha256);
        }

        /// <summary>What the backup recorded about an object besides its JSON, from its envelope; null when it can't be read.</summary>
        public MtBrowserObjectInfo GetObjectInfo(string sha256)
        {
            string envelope;
            try { envelope = ReadEnvelope(sha256); }
            catch (System.IO.IOException) { return null; }
            catch (ArgumentException) { return null; }
            if (string.IsNullOrEmpty(envelope)) return null;
            try
            {
                using (var doc = MtBackupJson.Parse(envelope))
                {
                    JsonElement meta;
                    if (!doc.RootElement.TryGetProperty("$maester", out meta) || meta.ValueKind != JsonValueKind.Object) return null;
                    var info = new MtBrowserObjectInfo
                    {
                        Type = MtBackupStore.GetString(meta, "type"),
                        Key = MtBackupStore.GetString(meta, "key"),
                        Name = MtBackupStore.GetString(meta, "name"),
                        ApiVersion = MtBackupStore.GetString(meta, "apiVersion"),
                        Source = MtBackupStore.GetString(meta, "source"),
                        ContentHash = MtBackupStore.GetString(meta, "contentHash"),
                        Sha256 = sha256,
                    };
                    JsonElement vol;
                    if (meta.TryGetProperty("volatile", out vol) && vol.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var v in vol.EnumerateArray()) { if (v.ValueKind == JsonValueKind.String) info.Volatile.Add(v.GetString()); }
                    }
                    return info;
                }
            }
            catch (JsonException)
            {
                return null;
            }
        }

        /// <summary>The stored envelope of an object, by its SHA-256.</summary>
        public string ReadEnvelope(string sha256)
        {
            if (string.IsNullOrEmpty(sha256)) return null;
            string json;
            if (!_objects.TryGetValue(sha256, out json))
            {
                json = _store.ReadObject(sha256);
                _objects[sha256] = json;
            }
            return json;
        }

        /// <summary>The object's own JSON (the envelope's <c>object</c>), pretty-printed, one entry per line.</summary>
        public List<MtBrowserJsonLine> GetJsonLines(string sha256)
        {
            var lines = new List<MtBrowserJsonLine>();
            string envelope = ReadEnvelope(sha256);
            if (envelope == null) return lines;
            using (var doc = MtBackupJson.Parse(envelope))
            {
                var root = doc.RootElement;
                var volatilePaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                JsonElement meta, vol, obj;
                if (root.TryGetProperty("$maester", out meta) && meta.ValueKind == JsonValueKind.Object &&
                    meta.TryGetProperty("volatile", out vol) && vol.ValueKind == JsonValueKind.Array)
                {
                    foreach (var v in vol.EnumerateArray()) if (v.ValueKind == JsonValueKind.String) volatilePaths.Add(v.GetString());
                }
                if (!root.TryGetProperty("object", out obj)) obj = root;
                var writer = new JsonLineWriter(lines, volatilePaths);
                writer.Write(obj, null, string.Empty, 0, false, false);
            }
            return lines;
        }

        /// <summary>The changes between two backups (see <see cref="MtBackupDiff.Compare"/>).</summary>
        public MtBackupChange[] Compare(string fromSnapshotId, string toSnapshotId)
        {
            return MtBackupDiff.Compare(_store, fromSnapshotId, toSnapshotId);
        }

        /// <summary>
        /// A line diff of two objects' pretty-printed JSON. Either SHA-256 may be null (an added or removed object).
        /// Without <paramref name="includeVolatile"/>, volatile lines are left out of both sides first, so a changed
        /// timestamp is not shown as a change.
        /// </summary>
        public List<MtBrowserDiffLine> Diff(string fromSha256, string toSha256, bool includeVolatile)
        {
            var a = Filter(fromSha256 == null ? new List<MtBrowserJsonLine>() : GetJsonLines(fromSha256), includeVolatile);
            var b = Filter(toSha256 == null ? new List<MtBrowserJsonLine>() : GetJsonLines(toSha256), includeVolatile);
            return LineDiff(a, b);
        }

        /// <summary>
        /// The versions of one object, oldest first, from the engine's object history
        /// (<see cref="MtBackupHistory.GetHistory"/>): runs of backups in which it had the same content hash. A backup
        /// that did not read the object's type neither ends nor extends a version.
        /// </summary>
        public List<MtBrowserVersion> GetHistory(string type, string key)
        {
            var versions = new List<MtBrowserVersion>();
            var history = LoadHistory(type, key);
            if (history == null || history.Versions == null) return versions;
            foreach (var v in history.Versions)
            {
                versions.Add(new MtBrowserVersion
                {
                    Version = v.Version, ContentHash = v.ContentHash, Sha256 = v.LastSha256,
                    FirstSnapshotId = v.FirstSnapshotId, LastSnapshotId = v.LastSnapshotId,
                    First = TimeOf(v.FirstSnapshotId), Last = TimeOf(v.LastSnapshotId), BackupCount = v.SnapshotCount,
                    Paths = v.Paths ?? new string[0], RemovedInSnapshotId = v.RemovedInSnapshotId,
                });
            }
            return versions;
        }

        /// <summary>
        /// Each line of the object's JSON in its newest version, without volatile properties, with the backup in which
        /// that line last changed (<see cref="MtBackupHistory.Blame(MtBackupStore, MtBackupObjectHistory)"/>).
        /// </summary>
        public List<MtBrowserBlameLine> GetBlame(string type, string key)
        {
            var result = new List<MtBrowserBlameLine>();
            var history = LoadHistory(type, key);
            if (history == null) return result;
            foreach (var line in MtBackupHistory.Blame(_store, history))
            {
                result.Add(new MtBrowserBlameLine { Text = line.Text, Version = line.Version, SnapshotId = line.SnapshotId, Timestamp = TimeOf(line.SnapshotId) });
            }
            return result;
        }

        private MtBackupObjectHistory LoadHistory(string type, string key)
        {
            string cacheKey = (type ?? string.Empty) + "\u0000" + (key ?? string.Empty).ToLowerInvariant();
            MtBackupObjectHistory history;
            if (!_histories.TryGetValue(cacheKey, out history))
            {
                history = MtBackupHistory.GetHistory(_store, TenantId, type, key);
                _histories[cacheKey] = history;
            }
            return history;
        }

        private DateTime TimeOf(string snapshotId)
        {
            foreach (var s in Snapshots) if (s.SnapshotId == snapshotId) return s.Timestamp;
            return DateTime.MinValue;
        }

        private static List<MtBrowserJsonLine> Filter(List<MtBrowserJsonLine> lines, bool includeVolatile)
        {
            if (includeVolatile) return lines;
            return lines.FindAll(l => !l.Volatile);
        }

        /// <summary>For each line of <paramref name="b"/>, the index of the line of <paramref name="a"/> it matches in a longest common subsequence, or -1.</summary>
        private static int[] MatchLines(List<MtBrowserJsonLine> a, List<MtBrowserJsonLine> b)
        {
            // Volatile lines match on their path, so a changed timestamp keeps the line's origin.
            Func<MtBrowserJsonLine, string> keyOf = l => l.Volatile ? "\u0001" + l.Path : l.Text;
            var match = new int[b.Count];
            for (int j = 0; j < b.Count; j++) match[j] = -1;

            // The common start and end match one to one; only the middle needs the quadratic table.
            int start = 0;
            while (start < a.Count && start < b.Count && keyOf(a[start]) == keyOf(b[start])) { match[start] = start; start++; }
            int endA = a.Count, endB = b.Count;
            while (endA > start && endB > start && keyOf(a[endA - 1]) == keyOf(b[endB - 1])) { endA--; endB--; match[endB] = endA; }

            int n = endA - start, m = endB - start;
            // A middle too large for the table (millions of cells) is shown as removed then added.
            if (n == 0 || m == 0 || (long)n * m > 4000000) return match;
            var lcs = new int[n + 1, m + 1];
            for (int i = n - 1; i >= 0; i--)
                for (int j = m - 1; j >= 0; j--)
                    lcs[i, j] = keyOf(a[start + i]) == keyOf(b[start + j]) ? lcs[i + 1, j + 1] + 1 : Math.Max(lcs[i + 1, j], lcs[i, j + 1]);
            int x = 0, y = 0;
            while (x < n && y < m)
            {
                if (keyOf(a[start + x]) == keyOf(b[start + y])) { match[start + y] = start + x; x++; y++; }
                else if (lcs[x + 1, y] >= lcs[x, y + 1]) x++;
                else y++;
            }
            return match;
        }

        private static List<MtBrowserDiffLine> LineDiff(List<MtBrowserJsonLine> a, List<MtBrowserJsonLine> b)
        {
            int[] match = MatchLines(a, b);
            var result = new List<MtBrowserDiffLine>();
            int x = 0;
            for (int j = 0; j < b.Count; j++)
            {
                int old = match[j];
                if (old < 0)
                {
                    // Removed lines come before the added lines that replace them.
                    int next = a.Count;
                    for (int k = j + 1; k < b.Count; k++) { if (match[k] >= 0) { next = match[k]; break; } }
                    for (; x < next; x++) result.Add(new MtBrowserDiffLine { Kind = MtBrowserDiffKind.Removed, Text = a[x].Text, Volatile = a[x].Volatile });
                    result.Add(new MtBrowserDiffLine { Kind = MtBrowserDiffKind.Added, Text = b[j].Text, Volatile = b[j].Volatile });
                    continue;
                }
                for (; x < old; x++) result.Add(new MtBrowserDiffLine { Kind = MtBrowserDiffKind.Removed, Text = a[x].Text, Volatile = a[x].Volatile });
                if (a[old].Text == b[j].Text)
                {
                    result.Add(new MtBrowserDiffLine { Kind = MtBrowserDiffKind.Same, Text = b[j].Text, Volatile = b[j].Volatile });
                }
                else
                {
                    // A volatile line matched on its path with another value.
                    result.Add(new MtBrowserDiffLine { Kind = MtBrowserDiffKind.Removed, Text = a[old].Text, Volatile = true });
                    result.Add(new MtBrowserDiffLine { Kind = MtBrowserDiffKind.Added, Text = b[j].Text, Volatile = true });
                }
                x = old + 1;
            }
            for (; x < a.Count; x++) result.Add(new MtBrowserDiffLine { Kind = MtBrowserDiffKind.Removed, Text = a[x].Text, Volatile = a[x].Volatile });
            return result;
        }

        private SnapshotData Load(string snapshotId)
        {
            SnapshotData data;
            if (_snapshots.TryGetValue(snapshotId ?? string.Empty, out data)) return data;
            data = new SnapshotData();
            using (var doc = MtBackupJson.Parse(_store.ReadManifest(snapshotId)))
            {
                var root = doc.RootElement;
                JsonElement types;
                if (root.TryGetProperty("types", out types) && types.ValueKind == JsonValueKind.Array)
                {
                    foreach (var t in types.EnumerateArray())
                    {
                        if (t.ValueKind != JsonValueKind.Object) continue;
                        string type = MtBackupStore.GetString(t, "type");
                        if (string.IsNullOrEmpty(type)) continue;
                        data.Types.Add(new MtBrowserTypeRow { Type = type, Status = MtBackupStore.GetString(t, "status") ?? "unknown" });
                    }
                }
                JsonElement gaps;
                if (root.TryGetProperty("gaps", out gaps) && gaps.ValueKind == JsonValueKind.Array)
                {
                    foreach (var g in gaps.EnumerateArray())
                    {
                        if (g.ValueKind != JsonValueKind.Object) continue;
                        string type = MtBackupStore.GetString(g, "type");
                        var row = data.Types.Find(t => t.Type == type);
                        if (row == null) continue;
                        string key = MtBackupStore.GetString(g, "key");
                        string detail = MtBackupStore.GetString(g, "detail") ?? MtBackupStore.GetString(g, "reason");
                        if (string.IsNullOrEmpty(key)) { if (row.GapDetail == null) row.GapDetail = detail; }
                        else if (!row.ObjectGaps.ContainsKey(key)) row.ObjectGaps[key] = detail;
                    }
                }
                foreach (var o in MtBackupStore.EnumerateManifestObjects(root))
                {
                    List<MtBrowserObjectRow> rows;
                    if (!data.Objects.TryGetValue(o.Type ?? string.Empty, out rows))
                    {
                        rows = new List<MtBrowserObjectRow>();
                        data.Objects.Add(o.Type ?? string.Empty, rows);
                    }
                    rows.Add(new MtBrowserObjectRow { Type = o.Type, Key = o.Key, Name = o.Name, Sha256 = o.Sha256, ContentHash = o.ContentHash });
                }
            }
            foreach (var rows in data.Objects.Values)
            {
                rows.Sort((a, b) =>
                {
                    int c = string.Compare(a.Label, b.Label, StringComparison.OrdinalIgnoreCase);
                    return c != 0 ? c : string.CompareOrdinal(a.Key, b.Key);
                });
            }
            foreach (var t in data.Types)
            {
                List<MtBrowserObjectRow> rows;
                t.Count = data.Objects.TryGetValue(t.Type, out rows) ? rows.Count : 0;
            }
            data.Types.Sort((a, b) => string.CompareOrdinal(a.Type, b.Type));
            _snapshots[snapshotId] = data;
            return data;
        }

        /// <summary>The time zone the browser shows times in: the computer's own, unless a test sets another.</summary>
        public static TimeZoneInfo TimeZone { get; set; } = TimeZoneInfo.Local;

        /// <summary>A time as the browser shows it, in <see cref="TimeZone"/>.</summary>
        public static string FormatTime(DateTime timestamp)
        {
            return TimeZoneInfo.ConvertTimeFromUtc(timestamp.ToUniversalTime(), TimeZone).ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture);
        }

        /// <summary>The offset of <see cref="TimeZone"/> from UTC at a time, such as UTC+11 or UTC+5:30 (UTC when it is UTC).</summary>
        public static string FormatOffset(DateTime timestamp)
        {
            var offset = TimeZone.GetUtcOffset(timestamp.ToUniversalTime());
            if (offset == TimeSpan.Zero) return "UTC";
            string sign = offset < TimeSpan.Zero ? "-" : "+";
            var abs = offset.Duration();
            return "UTC" + sign + abs.Hours.ToString(CultureInfo.InvariantCulture) + (abs.Minutes == 0 ? string.Empty : ":" + abs.Minutes.ToString("00", CultureInfo.InvariantCulture));
        }

        private sealed class SnapshotData
        {
            public readonly List<MtBrowserTypeRow> Types = new List<MtBrowserTypeRow>();
            public readonly Dictionary<string, List<MtBrowserObjectRow>> Objects = new Dictionary<string, List<MtBrowserObjectRow>>(StringComparer.Ordinal);
        }

        /// <summary>Writes a JSON value as indented lines, recording each line's property path and whether it is volatile.</summary>
        private sealed class JsonLineWriter
        {
            private readonly List<MtBrowserJsonLine> _lines;
            private readonly HashSet<string> _volatile;

            public JsonLineWriter(List<MtBrowserJsonLine> lines, HashSet<string> volatilePaths)
            {
                _lines = lines;
                _volatile = volatilePaths;
            }

            public void Write(JsonElement value, string name, string path, int depth, bool comma, bool isVolatile)
            {
                string indent = new string(' ', depth * 2);
                string prefix = indent + (name == null ? string.Empty : Quote(name) + ": ");
                string suffix = comma ? "," : string.Empty;
                if (value.ValueKind == JsonValueKind.Object)
                {
                    var props = new List<JsonProperty>();
                    foreach (var p in value.EnumerateObject()) props.Add(p);
                    if (props.Count == 0) { Add(prefix + "{}" + suffix, path, isVolatile); return; }
                    Add(prefix + "{", path, isVolatile);
                    for (int i = 0; i < props.Count; i++)
                    {
                        string childPath = path.Length == 0 ? props[i].Name : path + "." + props[i].Name;
                        bool childVolatile = isVolatile || _volatile.Contains(childPath);
                        Write(props[i].Value, props[i].Name, childPath, depth + 1, i < props.Count - 1, childVolatile);
                    }
                    Add(indent + "}" + suffix, path, isVolatile);
                }
                else if (value.ValueKind == JsonValueKind.Array)
                {
                    int count = value.GetArrayLength();
                    if (count == 0) { Add(prefix + "[]" + suffix, path, isVolatile); return; }
                    Add(prefix + "[", path, isVolatile);
                    int i = 0;
                    foreach (var item in value.EnumerateArray())
                    {
                        Write(item, null, path, depth + 1, i < count - 1, isVolatile);
                        i++;
                    }
                    Add(indent + "]" + suffix, path, isVolatile);
                }
                else
                {
                    Add(prefix + value.GetRawText() + suffix, path, isVolatile);
                }
            }

            private void Add(string text, string path, bool isVolatile)
            {
                _lines.Add(new MtBrowserJsonLine { Text = text, Path = path, Volatile = isVolatile });
            }

            private static string Quote(string s)
            {
                var sb = new StringBuilder();
                MtBackupJson.WriteString(sb, s);
                return sb.ToString();
            }
        }
    }
}
