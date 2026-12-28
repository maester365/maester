using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Maester.Engine.Backup.Restore
{
    /// <summary>One line of a restore journal.</summary>
    public sealed class MtRestoreJournalEntry
    {
        /// <summary>When (UTC, ISO 8601).</summary>
        public string At { get; set; }

        /// <summary>The step, or empty for an entry about the whole run.</summary>
        public string StepId { get; set; }

        /// <summary><c>started</c>, <c>done</c>, <c>failed</c>, <c>skipped</c>, <c>verified</c>, <c>verifyFailed</c>, <c>runStarted</c> or <c>runEnded</c>.</summary>
        public string Status { get; set; }

        /// <summary>The key a create gave the object.</summary>
        public string NewKey { get; set; }

        /// <summary>What went wrong, or what verify found.</summary>
        public string Message { get; set; }

        /// <summary>The request that failed: method and path.</summary>
        public string Request { get; set; }

        /// <summary>HTTP status of a failed request, or 0.</summary>
        public int HttpStatus { get; set; }

        /// <summary>Graph's error body of a failed request.</summary>
        public string ErrorBody { get; set; }

        /// <summary>Properties that differed at verify.</summary>
        public string[] Properties { get; set; }

        /// <summary>The machine or worker that wrote the entry.</summary>
        public string Node { get; set; }
    }

    /// <summary>
    /// Restore plans, their journals and lineage records, kept in the backup store:
    /// <c>restores/&lt;planId&gt;/plan.json</c> (written once), <c>restores/&lt;planId&gt;/journal.ndjson</c> (one line
    /// per step event, appended) and <c>maps/&lt;tenant&gt;_&lt;tenant&gt;.ndjson</c> (old key to new key, for each object a
    /// restore recreated). A run that stops can be resumed from the journal on any machine that opens the store.
    /// </summary>
    public static class MtRestoreJournal
    {
        private static readonly Regex PlanIdPattern = new Regex("^[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}$", RegexOptions.CultureInvariant, MtBackupJson.RegexTimeout);

        private static readonly JsonSerializerOptions LineOptions = new JsonSerializerOptions
        {
            PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
            PropertyNameCaseInsensitive = true,
            WriteIndented = false,
            DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingDefault,
        };

        /// <summary>Throws unless the ID is a plan ID.</summary>
        public static string ValidatePlanId(string planId)
        {
            if (string.IsNullOrEmpty(planId) || !PlanIdPattern.IsMatch(planId)) throw new ArgumentException("Not a restore plan id: '" + planId + "'.", nameof(planId));
            return planId;
        }

        private static string PlanFolder(MtBackupStore store, string planId) => Path.Combine(store.Root, "restores", ValidatePlanId(planId));

        /// <summary>Saves a plan. A plan is written once: saving a different plan under the same ID throws.</summary>
        public static string SavePlan(MtBackupStore store, MtRestorePlan plan)
        {
            if (store == null) throw new ArgumentNullException(nameof(store));
            if (plan == null) throw new ArgumentNullException(nameof(plan));
            string folder = PlanFolder(store, plan.PlanId);
            Directory.CreateDirectory(folder);
            string file = Path.Combine(folder, "plan.json");
            string json = plan.ToJson();
            if (File.Exists(file))
            {
                if (!string.Equals(File.ReadAllText(file), json, StringComparison.Ordinal)) throw new IOException("Restore plan " + plan.PlanId + " already exists with different content.");
                return file;
            }
            string temp = file + "." + Guid.NewGuid().ToString("n") + ".tmp";
            File.WriteAllText(temp, json, new UTF8Encoding(false));
            File.Move(temp, file);
            return file;
        }

        /// <summary>Reads a saved plan.</summary>
        public static MtRestorePlan LoadPlan(MtBackupStore store, string planId)
        {
            string file = Path.Combine(PlanFolder(store, planId), "plan.json");
            if (!File.Exists(file)) throw new FileNotFoundException("There is no restore plan " + planId + " in the store.", file);
            return MtRestorePlan.FromJson(File.ReadAllText(file));
        }

        /// <summary>The IDs of the saved plans, oldest first.</summary>
        public static string[] ListPlans(MtBackupStore store)
        {
            string root = Path.Combine(store.Root, "restores");
            if (!Directory.Exists(root)) return Array.Empty<string>();
            var ids = new List<string>();
            foreach (string dir in Directory.GetDirectories(root))
            {
                string name = Path.GetFileName(dir);
                if (PlanIdPattern.IsMatch(name) && File.Exists(Path.Combine(dir, "plan.json"))) ids.Add(name);
            }
            ids.Sort(StringComparer.Ordinal);
            return ids.ToArray();
        }

        /// <summary>Appends an entry to a plan's journal; <see cref="MtRestoreJournalEntry.At"/> is filled in when empty.</summary>
        public static void Append(MtBackupStore store, string planId, MtRestoreJournalEntry entry)
        {
            if (entry == null) throw new ArgumentNullException(nameof(entry));
            if (string.IsNullOrEmpty(entry.At)) entry.At = DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);
            if (string.IsNullOrEmpty(entry.Node)) entry.Node = Environment.MachineName;
            string folder = PlanFolder(store, planId);
            Directory.CreateDirectory(folder);
            AppendLine(Path.Combine(folder, "journal.ndjson"), JsonSerializer.Serialize(entry, LineOptions));
        }

        /// <summary>Reads a plan's journal, oldest first. A line that cannot be read (a write cut short) is left out.</summary>
        public static MtRestoreJournalEntry[] ReadJournal(MtBackupStore store, string planId)
        {
            string file = Path.Combine(PlanFolder(store, planId), "journal.ndjson");
            var entries = new List<MtRestoreJournalEntry>();
            if (!File.Exists(file)) return entries.ToArray();
            foreach (string line in ReadLines(file))
            {
                if (string.IsNullOrWhiteSpace(line)) continue;
                try
                {
                    var e = JsonSerializer.Deserialize<MtRestoreJournalEntry>(line, LineOptions);
                    if (e != null) entries.Add(e);
                }
                catch (JsonException)
                {
                    // A line cut short by a crash; the step it was about runs again.
                }
            }
            return entries.ToArray();
        }

        /// <summary>
        /// The state of each step from a journal: its last status, and for a create the key it gave. Steps the journal
        /// does not name are not in the result.
        /// </summary>
        public static Dictionary<string, MtRestoreJournalEntry> StepStates(MtBackupStore store, string planId)
        {
            var states = new Dictionary<string, MtRestoreJournalEntry>(StringComparer.Ordinal);
            foreach (var e in ReadJournal(store, planId))
            {
                if (string.IsNullOrEmpty(e.StepId)) continue;
                if (states.TryGetValue(e.StepId, out var previous) && string.IsNullOrEmpty(e.NewKey)) e.NewKey = previous.NewKey;
                states[e.StepId] = e;
            }
            return states;
        }

        /// <summary>Records that a restore recreated an object of a type under a new key.</summary>
        public static void AppendLineage(MtBackupStore store, string tenantId, string type, string fromKey, string toKey, string planId)
        {
            string tenant = MtBackupStore.NormalizeTenantId(tenantId);
            string folder = Path.Combine(store.Root, "maps");
            Directory.CreateDirectory(folder);
            var line = new JsonObject
            {
                ["type"] = type,
                ["fromTenant"] = tenant,
                ["fromKey"] = fromKey,
                ["toTenant"] = tenant,
                ["toKey"] = toKey,
                ["how"] = "restore",
                ["planId"] = planId,
                ["at"] = DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture),
            };
            AppendLine(Path.Combine(folder, tenant + "_" + tenant + ".ndjson"), line.ToJsonString());
        }

        /// <summary>
        /// The lineage of a tenant: <c>type|old key</c> to the newest key a restore gave the object. A chain (a recreated
        /// object recreated again) resolves to its last key.
        /// </summary>
        public static Dictionary<string, string> ReadLineage(MtBackupStore store, string tenantId)
        {
            string tenant = MtBackupStore.NormalizeTenantId(tenantId);
            var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            string file = Path.Combine(store.Root, "maps", tenant + "_" + tenant + ".ndjson");
            if (!File.Exists(file)) return map;
            foreach (string line in ReadLines(file))
            {
                if (string.IsNullOrWhiteSpace(line)) continue;
                try
                {
                    var o = JsonNode.Parse(line) as JsonObject;
                    string type = (string)o?["type"];
                    string from = (string)o?["fromKey"];
                    string to = (string)o?["toKey"];
                    if (!string.IsNullOrEmpty(type) && !string.IsNullOrEmpty(from) && !string.IsNullOrEmpty(to)) map[type + "|" + from] = to;
                }
                catch (JsonException)
                {
                    // A line cut short by a crash.
                }
            }
            return map;
        }

        private static void AppendLine(string file, string line)
        {
            // One write per line with the file opened for append, so two workers never interleave within a line.
            byte[] bytes = new UTF8Encoding(false).GetBytes(line.Replace("\r", string.Empty).Replace("\n", string.Empty) + "\n");
            for (int attempt = 0; ; attempt++)
            {
                try
                {
                    using (var fs = new FileStream(file, FileMode.Append, FileAccess.Write, FileShare.Read))
                    {
                        fs.Write(bytes, 0, bytes.Length);
                        fs.Flush(true);
                    }
                    return;
                }
                catch (IOException) when (attempt < 20)
                {
                    System.Threading.Thread.Sleep(50);
                }
            }
        }

        private static IEnumerable<string> ReadLines(string file)
        {
            using (var fs = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var reader = new StreamReader(fs, new UTF8Encoding(false)))
            {
                string line;
                while ((line = reader.ReadLine()) != null) yield return line;
            }
        }
    }
}
