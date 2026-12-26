using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Maester.Engine.Backup
{
    /// <summary>
    /// A backup store in a local folder. Offline: PowerShell reads the tenant and passes JSON text in.
    /// </summary>
    /// <remarks>
    /// <para>Layout under the root:</para>
    /// <code>
    /// maester-backup.json                          formatVersion, repositoryId, created
    /// objects/&lt;first 2 hex&gt;/&lt;sha256&gt;.json          one envelope, named by the SHA-256 of its bytes
    /// snapshots/&lt;yyyyMMddTHHmmssZ&gt;_&lt;tenantId&gt;.json  one manifest per run
    /// locks/&lt;tenantId&gt;.lock                       held by a run while it writes
    /// </code>
    /// <para>Every file is written to a temporary file in its own folder and renamed into place, so a
    /// reader never sees a half-written file. Object files are never overwritten (the same name means the
    /// same bytes) and a snapshot's manifest, written last, is never replaced. Snapshot IDs, tenant IDs
    /// and SHA-256 values are checked against strict patterns before they become part of a path, so no
    /// argument can name a file outside the root.</para>
    /// </remarks>
    public sealed class MtBackupStore
    {
        /// <summary>Format version written to maester-backup.json and expected in manifests.</summary>
        public const string FormatVersion = "1.0.0";

        /// <summary>Age after which a lock is treated as left behind by a run that died.</summary>
        public static readonly TimeSpan StaleLockAge = TimeSpan.FromHours(6);

        private static readonly Regex TenantIdPattern = new Regex(
            "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", RegexOptions.CultureInvariant, MtBackupJson.RegexTimeout);

        private static readonly Regex SnapshotIdPattern = new Regex(
            "^(?<time>[0-9]{8}T[0-9]{6}Z)_(?<tenant>[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$",
            RegexOptions.CultureInvariant, MtBackupJson.RegexTimeout);

        private static readonly Regex Sha256Pattern = new Regex("^[0-9a-f]{64}$", RegexOptions.CultureInvariant, MtBackupJson.RegexTimeout);

        private static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false, true);

        private MtBackupStore(string root, string repositoryId, string created)
        {
            Root = root;
            RepositoryId = repositoryId;
            Created = created;
        }

        /// <summary>Full path of the store's root folder.</summary>
        public string Root { get; }

        /// <summary>The store's <c>repositoryId</c> from maester-backup.json.</summary>
        public string RepositoryId { get; }

        /// <summary>The store's <c>created</c> time from maester-backup.json, as written.</summary>
        public string Created { get; }

        private string ObjectsFolder => System.IO.Path.Combine(Root, "objects");

        private string SnapshotsFolder => System.IO.Path.Combine(Root, "snapshots");

        private string LocksFolder => System.IO.Path.Combine(Root, "locks");

        /// <summary>
        /// Opens the store at a folder, creating the folder, maester-backup.json and the objects, snapshots
        /// and locks folders when they are missing. Throws when maester-backup.json has another major format version.
        /// </summary>
        public static MtBackupStore Open(string root)
        {
            if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("A store path is required.", nameof(root));
            string full = System.IO.Path.GetFullPath(root);
            Directory.CreateDirectory(full);
            Directory.CreateDirectory(System.IO.Path.Combine(full, "objects"));
            Directory.CreateDirectory(System.IO.Path.Combine(full, "snapshots"));
            Directory.CreateDirectory(System.IO.Path.Combine(full, "locks"));

            string markerPath = System.IO.Path.Combine(full, "maester-backup.json");
            if (!File.Exists(markerPath))
            {
                var sb = new StringBuilder();
                sb.Append("{\"created\":");
                MtBackupJson.WriteString(sb, DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture));
                sb.Append(",\"formatVersion\":");
                MtBackupJson.WriteString(sb, FormatVersion);
                sb.Append(",\"repositoryId\":");
                MtBackupJson.WriteString(sb, Guid.NewGuid().ToString("D"));
                sb.Append('}');
                // Another process may create it at the same moment: then its file wins and is read below.
                WriteNewFile(markerPath, MtBackupJson.Canonicalize(sb.ToString()));
            }

            using (var doc = MtBackupJson.Parse(File.ReadAllText(markerPath, Utf8NoBom)))
            {
                var r = doc.RootElement;
                string version = GetString(r, "formatVersion");
                if (version == null || !version.StartsWith("1.", StringComparison.Ordinal))
                {
                    throw new InvalidDataException(
                        "The backup store at '" + full + "' has format version '" + version + "'; this version of Maester reads format 1.x.");
                }
                return new MtBackupStore(full, GetString(r, "repositoryId"), GetString(r, "created"));
            }
        }

        /// <summary>
        /// Takes the write lock for a tenant: creates locks/&lt;tenantId&gt;.lock holding the process ID, host
        /// name and time. Dispose the result to release it. Throws <see cref="MtBackupLockException"/> when
        /// another run holds a lock younger than <see cref="StaleLockAge"/>; an older lock is removed and taken.
        /// </summary>
        public IDisposable AcquireLock(string tenantId)
        {
            string tenant = NormalizeTenantId(tenantId);
            string path = System.IO.Path.Combine(LocksFolder, tenant + ".lock");
            string token = Guid.NewGuid().ToString("N");

            var sb = new StringBuilder();
            sb.Append("{\"acquiredAt\":");
            MtBackupJson.WriteString(sb, DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture));
            sb.Append(",\"host\":");
            MtBackupJson.WriteString(sb, Environment.MachineName);
            sb.Append(",\"pid\":").Append(Environment.ProcessId.ToString(CultureInfo.InvariantCulture));
            sb.Append(",\"tenantId\":");
            MtBackupJson.WriteString(sb, tenant);
            sb.Append(",\"token\":");
            MtBackupJson.WriteString(sb, token);
            sb.Append('}');
            string content = MtBackupJson.Canonicalize(sb.ToString());

            for (int attempt = 0; attempt < 2; attempt++)
            {
                if (TryCreateExclusive(path, content)) return new LockHandle(path, token);

                LockInfo held = ReadLock(path);
                if (held == null) continue; // removed between our attempt and the read
                if (DateTime.UtcNow - held.AcquiredAt < StaleLockAge)
                {
                    throw new MtBackupLockException(
                        string.Format(CultureInfo.InvariantCulture,
                            "Another backup run holds the lock for tenant {0}: process {1} on host '{2}' since {3:yyyy-MM-ddTHH:mm:ssZ}. " +
                            "Wait for it to finish, or if no run is active delete '{4}'. A lock older than {5} hours is ignored.",
                            tenant, held.Pid ?? "?", held.Host ?? "?", held.AcquiredAt, path, StaleLockAge.TotalHours),
                        path);
                }
                try { File.Delete(path); } catch (IOException) { }
            }
            throw new MtBackupLockException("Could not take the lock for tenant " + tenant + " at '" + path + "'.", path);
        }

        /// <summary>
        /// Writes an object envelope and returns its reference. The object is canonicalized, its content hash
        /// is computed without the volatile properties, and the envelope is written to
        /// objects/&lt;2 hex&gt;/&lt;sha256&gt;.json unless that file already exists (same name, same bytes).
        /// Redaction is not applied here: call <see cref="MtBackupJson.Redact"/> first.
        /// </summary>
        /// <remarks>
        /// The envelope's <c>$maester</c> holds <c>apiVersion</c>, <c>contentHash</c>, <c>key</c>, <c>name</c>,
        /// <c>source</c>, <c>type</c> and <c>volatile</c> (the sorted names left out of the content hash, so a
        /// stored object can be compared without the catalogue that wrote it).
        /// </remarks>
        public MtBackupObjectRef WriteObject(string type, string apiVersion, string source, string key, string name,
            string objectJson, string[] volatileProperties)
        {
            return WriteObject(type, apiVersion, source, key, name, objectJson, volatileProperties, null);
        }

        /// <summary>
        /// As <see cref="WriteObject(string, string, string, string, string, string, string[])"/>, and sorts the
        /// arrays of strings at <paramref name="sortedArrayPaths"/> (the catalogue's <c>"ids": true</c> children)
        /// before hashing.
        /// </summary>
        public MtBackupObjectRef WriteObject(string type, string apiVersion, string source, string key, string name,
            string objectJson, string[] volatileProperties, string[] sortedArrayPaths)
        {
            if (string.IsNullOrWhiteSpace(type)) throw new ArgumentException("A type is required.", nameof(type));

            string canonicalObject = MtBackupJson.Canonicalize(objectJson, sortedArrayPaths);
            var volatileNames = new SortedSet<string>(StringComparer.Ordinal);
            if (volatileProperties != null)
            {
                foreach (var v in volatileProperties) { if (!string.IsNullOrEmpty(v)) volatileNames.Add(v); }
            }
            var volatileArray = new string[volatileNames.Count];
            volatileNames.CopyTo(volatileArray);
            string contentHash = MtBackupJson.ContentHash(canonicalObject, volatileArray);

            var sb = new StringBuilder();
            sb.Append("{\"$maester\":{\"apiVersion\":");
            WriteNullableString(sb, apiVersion);
            sb.Append(",\"contentHash\":");
            MtBackupJson.WriteString(sb, contentHash);
            sb.Append(",\"key\":");
            WriteNullableString(sb, key);
            sb.Append(",\"name\":");
            WriteNullableString(sb, name);
            sb.Append(",\"source\":");
            WriteNullableString(sb, source);
            sb.Append(",\"type\":");
            MtBackupJson.WriteString(sb, type);
            sb.Append(",\"volatile\":[");
            for (int i = 0; i < volatileArray.Length; i++)
            {
                if (i > 0) sb.Append(',');
                MtBackupJson.WriteString(sb, volatileArray[i]);
            }
            sb.Append("]},\"object\":").Append(canonicalObject).Append('}');

            // Canonical form is idempotent, so arrays sorted above stay sorted.
            string envelope = MtBackupJson.Canonicalize(sb.ToString());
            byte[] bytes = Utf8NoBom.GetBytes(envelope);
            string sha = MtBackupJson.Sha256Hex(bytes);

            string folder = System.IO.Path.Combine(ObjectsFolder, sha.Substring(0, 2));
            string path = System.IO.Path.Combine(folder, sha + ".json");
            bool written = false;
            if (!File.Exists(path))
            {
                Directory.CreateDirectory(folder);
                written = WriteNewFile(path, bytes);
            }

            return new MtBackupObjectRef
            {
                Type = type,
                Key = key,
                Name = name,
                Sha256 = sha,
                ContentHash = contentHash,
                Written = written,
            };
        }

        /// <summary>
        /// Writes a snapshot manifest (canonicalized) to snapshots/&lt;snapshotId&gt;.json and returns its path.
        /// The manifest must have <c>snapshotId</c> and <c>tenantId</c> that agree, every object it lists
        /// must already be in the store, and no (type, key) may appear twice. An existing manifest is never
        /// replaced.
        /// </summary>
        public string WriteManifest(string manifestJson)
        {
            string canonical = MtBackupJson.Canonicalize(manifestJson);
            string snapshotId;
            using (var doc = MtBackupJson.Parse(canonical))
            {
                var r = doc.RootElement;
                if (r.ValueKind != JsonValueKind.Object) throw new InvalidDataException("A manifest must be a JSON object.");
                snapshotId = ValidateSnapshotId(GetString(r, "snapshotId"));
                string tenant = GetString(r, "tenantId");
                if (tenant == null || !string.Equals(NormalizeTenantId(tenant), snapshotId.Substring(17), StringComparison.Ordinal))
                {
                    throw new InvalidDataException("The manifest's tenantId '" + tenant + "' does not match its snapshotId '" + snapshotId + "'.");
                }

                var seen = new HashSet<string>(StringComparer.Ordinal);
                foreach (var entry in EnumerateManifestObjects(r))
                {
                    string sha = ValidateSha256(entry.Sha256);
                    if (!File.Exists(ObjectPath(sha)))
                    {
                        throw new InvalidDataException("The manifest lists object " + sha + " (" + entry.Type + " " + entry.Key + "), which is not in the store.");
                    }
                    if (!seen.Add(entry.Type + "\n" + entry.Key))
                    {
                        throw new InvalidDataException("The manifest lists " + entry.Type + " '" + entry.Key + "' twice.");
                    }
                }
            }

            string path = System.IO.Path.Combine(SnapshotsFolder, snapshotId + ".json");
            if (File.Exists(path) || !WriteNewFile(path, Utf8NoBom.GetBytes(canonical)))
            {
                throw new IOException("Snapshot " + snapshotId + " already exists in the store.");
            }
            return path;
        }

        /// <summary>
        /// Lists the snapshots in the store, oldest first (by snapshot ID, then tenant), optionally for one tenant.
        /// A null or empty <paramref name="tenantId"/> lists every tenant (PowerShell passes $null to a string
        /// parameter as an empty string). Files in snapshots/ whose names are not snapshot IDs are ignored.
        /// </summary>
        public MtBackupSnapshotInfo[] ListSnapshots(string tenantId = null)
        {
            string tenant = string.IsNullOrEmpty(tenantId) ? null : NormalizeTenantId(tenantId);
            var list = new List<MtBackupSnapshotInfo>();
            foreach (string file in Directory.EnumerateFiles(SnapshotsFolder, "*.json"))
            {
                string id = System.IO.Path.GetFileNameWithoutExtension(file);
                Match m = SnapshotIdPattern.Match(id);
                if (!m.Success) continue;
                string t = m.Groups["tenant"].Value;
                if (tenant != null && t != tenant) continue;
                DateTime timestamp;
                if (!DateTime.TryParseExact(m.Groups["time"].Value, "yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture,
                    DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out timestamp))
                {
                    continue;
                }

                var info = new MtBackupSnapshotInfo { SnapshotId = id, TenantId = t, Timestamp = timestamp, Path = file };
                try
                {
                    using (var doc = MtBackupJson.Parse(File.ReadAllText(file, Utf8NoBom)))
                    {
                        var r = doc.RootElement;
                        info.Status = GetString(r, "status");
                        info.StartedAt = GetString(r, "startedAt");
                        info.CompletedAt = GetString(r, "completedAt");
                        info.MaesterVersion = GetString(r, "maesterVersion");
                        JsonElement types;
                        if (r.TryGetProperty("types", out types) && types.ValueKind == JsonValueKind.Array) info.TypeCount = types.GetArrayLength();
                        int count = 0;
                        foreach (var unused in EnumerateManifestObjects(r)) count++;
                        info.ObjectCount = count;
                        JsonElement gaps;
                        if (r.TryGetProperty("gaps", out gaps) && gaps.ValueKind == JsonValueKind.Array) info.GapCount = gaps.GetArrayLength();
                    }
                }
                catch (Exception ex) when (ex is IOException || ex is FormatException || ex is InvalidDataException || ex is DecoderFallbackException)
                {
                    info.Status = "invalid";
                }
                list.Add(info);
            }
            list.Sort((a, b) => string.CompareOrdinal(a.SnapshotId, b.SnapshotId));
            return list.ToArray();
        }

        /// <summary>
        /// True when the store holds a manifest for the snapshot ID. Backup-MtTenant asks, while it holds the
        /// tenant's lock, before it uses an ID, so a run that starts in the second another run's ID names waits for
        /// the next second instead of failing when it writes its manifest.
        /// </summary>
        public bool SnapshotExists(string snapshotId)
        {
            string id = ValidateSnapshotId(snapshotId);
            return File.Exists(System.IO.Path.Combine(SnapshotsFolder, id + ".json"));
        }

        /// <summary>Returns the manifest text of a snapshot. Throws FileNotFoundException when it is not in the store.</summary>
        public string ReadManifest(string snapshotId)
        {
            string id = ValidateSnapshotId(snapshotId);
            string path = System.IO.Path.Combine(SnapshotsFolder, id + ".json");
            if (!File.Exists(path)) throw new FileNotFoundException("Snapshot " + id + " is not in the store.", path);
            return File.ReadAllText(path, Utf8NoBom);
        }

        /// <summary>Returns the envelope text of an object. Throws FileNotFoundException when it is not in the store.</summary>
        public string ReadObject(string sha256)
        {
            string sha = ValidateSha256(sha256);
            string path = ObjectPath(sha);
            if (!File.Exists(path)) throw new FileNotFoundException("Object " + sha + " is not in the store.", path);
            return File.ReadAllText(path, Utf8NoBom);
        }

        /// <summary>True when the text is a valid snapshot ID: <c>yyyyMMddTHHmmssZ_&lt;lowercase tenant GUID&gt;</c>.</summary>
        public static bool IsValidSnapshotId(string snapshotId)
        {
            return snapshotId != null && SnapshotIdPattern.IsMatch(snapshotId);
        }

        /// <summary>Builds a snapshot ID from a UTC time and a tenant ID.</summary>
        public static string NewSnapshotId(DateTime startedAtUtc, string tenantId)
        {
            return startedAtUtc.ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture) + "_" + NormalizeTenantId(tenantId);
        }

        internal string ObjectPath(string sha)
        {
            return System.IO.Path.Combine(ObjectsFolder, sha.Substring(0, 2), sha + ".json");
        }

        internal sealed class ManifestObject
        {
            public string Type;
            public string Key;
            public string Name;
            public string Sha256;
            public string ContentHash;
        }

        /// <summary>Every object listed under the manifest's types, with its type.</summary>
        internal static IEnumerable<ManifestObject> EnumerateManifestObjects(JsonElement manifest)
        {
            JsonElement types;
            if (!manifest.TryGetProperty("types", out types) || types.ValueKind != JsonValueKind.Array) yield break;
            foreach (var t in types.EnumerateArray())
            {
                if (t.ValueKind != JsonValueKind.Object) continue;
                string type = GetString(t, "type");
                JsonElement objects;
                if (!t.TryGetProperty("objects", out objects) || objects.ValueKind != JsonValueKind.Array) continue;
                foreach (var o in objects.EnumerateArray())
                {
                    if (o.ValueKind != JsonValueKind.Object) continue;
                    yield return new ManifestObject
                    {
                        Type = type,
                        Key = GetString(o, "key") ?? string.Empty,
                        Name = GetString(o, "name"),
                        Sha256 = GetString(o, "sha256"),
                        ContentHash = GetString(o, "contentHash"),
                    };
                }
            }
        }

        internal static string GetString(JsonElement obj, string name)
        {
            JsonElement v;
            if (obj.ValueKind == JsonValueKind.Object && obj.TryGetProperty(name, out v))
            {
                if (v.ValueKind == JsonValueKind.String) return v.GetString();
                if (v.ValueKind == JsonValueKind.Number) return v.GetRawText();
            }
            return null;
        }

        internal static string ValidateSnapshotId(string snapshotId)
        {
            if (!IsValidSnapshotId(snapshotId))
            {
                throw new ArgumentException("'" + snapshotId + "' is not a valid snapshot ID (expected yyyyMMddTHHmmssZ_<tenant GUID in lowercase>).", nameof(snapshotId));
            }
            return snapshotId;
        }

        internal static string ValidateSha256(string sha256)
        {
            if (sha256 == null || !Sha256Pattern.IsMatch(sha256))
            {
                throw new ArgumentException("'" + sha256 + "' is not a valid SHA-256 (expected 64 lowercase hex characters).", nameof(sha256));
            }
            return sha256;
        }

        /// <summary>Checks that a tenant ID is a GUID in D format (any case) and returns it in lowercase.</summary>
        internal static string NormalizeTenantId(string tenantId)
        {
            string lower = tenantId == null ? null : tenantId.ToLowerInvariant();
            if (lower == null || !TenantIdPattern.IsMatch(lower))
            {
                throw new ArgumentException("'" + tenantId + "' is not a valid tenant ID (expected a GUID such as fa4efa4e-0000-4000-8000-000000000000).", nameof(tenantId));
            }
            return lower;
        }

        private static void WriteNullableString(StringBuilder sb, string value)
        {
            if (value == null) sb.Append("null");
            else MtBackupJson.WriteString(sb, value);
        }

        private static bool WriteNewFile(string path, string text)
        {
            return WriteNewFile(path, Utf8NoBom.GetBytes(text));
        }

        /// <summary>
        /// Writes bytes to a temporary file in the target's folder and renames it into place without
        /// overwriting. Returns false (and removes the temporary file) when the target already exists.
        /// </summary>
        private static bool WriteNewFile(string path, byte[] bytes)
        {
            string folder = System.IO.Path.GetDirectoryName(path);
            string temp = System.IO.Path.Combine(folder, "." + System.IO.Path.GetFileName(path) + "." + Guid.NewGuid().ToString("N") + ".tmp");
            try
            {
                using (var fs = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    fs.Write(bytes, 0, bytes.Length);
                    fs.Flush(true);
                }
                try
                {
                    File.Move(temp, path, false);
                    return true;
                }
                catch (IOException) when (File.Exists(path))
                {
                    return false;
                }
            }
            finally
            {
                if (File.Exists(temp)) File.Delete(temp);
            }
        }

        private static bool TryCreateExclusive(string path, string content)
        {
            try
            {
                using (var fs = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    byte[] bytes = Utf8NoBom.GetBytes(content);
                    fs.Write(bytes, 0, bytes.Length);
                    fs.Flush(true);
                }
                return true;
            }
            catch (IOException) when (File.Exists(path))
            {
                return false;
            }
        }

        private sealed class LockInfo
        {
            public DateTime AcquiredAt;
            public string Pid;
            public string Host;
            public string Token;
        }

        /// <summary>Reads a lock file; null when it does not exist. An unreadable lock is dated by its file time.</summary>
        private static LockInfo ReadLock(string path)
        {
            DateTime fileTime;
            string text;
            try
            {
                fileTime = File.GetLastWriteTimeUtc(path);
                text = File.ReadAllText(path, Utf8NoBom);
            }
            catch (FileNotFoundException) { return null; }
            catch (IOException) { return new LockInfo { AcquiredAt = DateTime.UtcNow }; }
            if (!File.Exists(path)) return null;

            var info = new LockInfo { AcquiredAt = fileTime };
            try
            {
                using (var doc = MtBackupJson.Parse(text))
                {
                    var r = doc.RootElement;
                    info.Pid = GetString(r, "pid");
                    info.Host = GetString(r, "host");
                    info.Token = GetString(r, "token");
                    DateTime at;
                    string acquired = GetString(r, "acquiredAt");
                    if (acquired != null && DateTime.TryParse(acquired, CultureInfo.InvariantCulture,
                        DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out at))
                    {
                        info.AcquiredAt = at;
                    }
                }
            }
            catch (FormatException) { }
            return info;
        }

        private sealed class LockHandle : IDisposable
        {
            private readonly string path;
            private readonly string token;
            private bool disposed;

            public LockHandle(string path, string token)
            {
                this.path = path;
                this.token = token;
            }

            public string Path => path;

            public void Dispose()
            {
                if (disposed) return;
                disposed = true;
                // Remove the file only while it is still ours: a run that found it stale may have replaced it.
                LockInfo held = ReadLock(path);
                if (held != null && held.Token == token)
                {
                    try { File.Delete(path); } catch (IOException) { }
                }
            }
        }
    }

    /// <summary>Thrown by <see cref="MtBackupStore.AcquireLock"/> when another run holds the tenant's lock.</summary>
    public sealed class MtBackupLockException : InvalidOperationException
    {
        /// <summary>Creates the exception.</summary>
        public MtBackupLockException(string message, string lockPath) : base(message)
        {
            LockPath = lockPath;
        }

        /// <summary>Path of the lock file.</summary>
        public string LockPath { get; }
    }
}
