using System;
using System.Collections.Generic;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;

namespace Maester.Engine.Backup.Restore
{
    /// <summary>What a restore step does.</summary>
    public static class MtRestoreAction
    {
        /// <summary>The live object already equals the backup.</summary>
        public const string NoChange = "noChange";
        /// <summary>PATCH the properties that differ.</summary>
        public const string Update = "update";
        /// <summary>POST a new object from the backup (it gets a new key).</summary>
        public const string Create = "create";
        /// <summary>Restore a soft-deleted object with its original key.</summary>
        public const string Undelete = "undelete";
        /// <summary>Add or remove related objects (a group's members or owners).</summary>
        public const string Children = "children";
        /// <summary>Remove an object the tenant has and the backup does not (planned only with -RemoveAdded).</summary>
        public const string Remove = "remove";
        /// <summary>Cannot be done; <see cref="MtRestoreStep.Reason"/> says why and what would unblock it.</summary>
        public const string Blocked = "blocked";
    }

    /// <summary>Follows lineage records (<c>type|old key</c> to new key) for a related directory object (a member or
    /// owner) whose type the backup does not record.</summary>
    public static class MtRestoreLineage
    {
        /// <summary>The key the latest restore gave the directory object <paramref name="key"/>, or the key itself.
        /// Only Entra types count, so another service's object that happens to share the key (a SharePoint theme
        /// named with a GUID) cannot hide the directory object's record; when Entra records disagree, the key is left
        /// as it is.</summary>
        public static string Follow(IDictionary<string, string> lineage, string key)
        {
            if (lineage == null || lineage.Count == 0 || string.IsNullOrEmpty(key)) return key;
            string current = key;
            for (int i = 0; i < 16; i++)
            {
                string next = null;
                bool ambiguous = false;
                foreach (var pair in lineage)
                {
                    int bar = pair.Key.LastIndexOf('|');
                    if (bar < 0 || !pair.Key.StartsWith("entra/", StringComparison.Ordinal)) continue;
                    if (!string.Equals(pair.Key.Substring(bar + 1), current, StringComparison.OrdinalIgnoreCase)) continue;
                    if (next != null && !string.Equals(next, pair.Value, StringComparison.OrdinalIgnoreCase)) { ambiguous = true; break; }
                    next = pair.Value;
                }
                if (ambiguous || next == null || string.Equals(next, current, StringComparison.OrdinalIgnoreCase)) break;
                current = next;
            }
            return current;
        }
    }

    /// <summary>One HTTP request of a step.</summary>
    public sealed class MtRestoreRequest
    {
        /// <summary>GET, POST, PATCH or DELETE.</summary>
        public string Method { get; set; }

        /// <summary>Path relative to the API version, such as <c>/identity/conditionalAccess/policies/{id}</c>, with keys filled in.</summary>
        public string Path { get; set; }

        /// <summary>The JSON body, or null.</summary>
        public string Body { get; set; }

        /// <summary>True when a failure of this request is reported but does not stop the run (adding a member that no longer exists).</summary>
        public bool ContinueOnError { get; set; }
    }

    /// <summary>One step of a restore plan: one object, one action.</summary>
    public sealed class MtRestoreStep
    {
        /// <summary>Step ID, <c>s1</c>, <c>s2</c>..., in the order steps run.</summary>
        public string Id { get; set; }

        /// <summary>Catalogue type.</summary>
        public string Type { get; set; }

        /// <summary>The object's key in the backup.</summary>
        public string Key { get; set; }

        /// <summary>The object's key in the tenant now: the backup key, or the key a lineage record or mapping gives.</summary>
        public string LiveKey { get; set; }

        /// <summary>The object's name.</summary>
        public string Name { get; set; }

        /// <summary>One of <see cref="MtRestoreAction"/>.</summary>
        public string Action { get; set; }

        /// <summary>True when the person asked for this object; false when the plan added it as a dependency.</summary>
        public bool Requested { get; set; }

        /// <summary>IDs of the steps that must succeed first.</summary>
        public string[] Needs { get; set; } = Array.Empty<string>();

        /// <summary>Why the step does what it does, in a sentence.</summary>
        public string Reason { get; set; }

        /// <summary>The properties (dotted paths) where the backup and the tenant differ.</summary>
        public string[] Properties { get; set; } = Array.Empty<string>();

        /// <summary>
        /// The properties the person chose to put back (dotted paths), when they chose some: the step writes and checks
        /// only these. Empty when the whole object is restored.
        /// </summary>
        public string[] Only { get; set; } = Array.Empty<string>();

        /// <summary>The requests the step sends, in order.</summary>
        public MtRestoreRequest[] Requests { get; set; } = Array.Empty<MtRestoreRequest>();

        /// <summary>The live object's content hash when the plan was made; Apply refuses the step if it has changed since.</summary>
        public string LiveContentHash { get; set; }

        /// <summary>Things to know that do not block the step.</summary>
        public string[] Warnings { get; set; } = Array.Empty<string>();

        /// <summary>The recipe's risk for the type.</summary>
        public string Risk { get; set; }

        /// <summary>The volatile properties of the backed-up object (from its envelope), so a run compares the way the plan did.</summary>
        public string[] Volatile { get; set; } = Array.Empty<string>();

        /// <summary>True when the step sends requests.</summary>
        [JsonIgnore]
        public bool Writes => Action == MtRestoreAction.Update || Action == MtRestoreAction.Create || Action == MtRestoreAction.Undelete || Action == MtRestoreAction.Children || Action == MtRestoreAction.Remove;
    }

    /// <summary>An edge of the plan's dependency graph: <see cref="From"/> names an object of <see cref="To"/>.</summary>
    public sealed class MtRestoreEdge
    {
        /// <summary>The step whose object holds the reference.</summary>
        public string From { get; set; }

        /// <summary>The step of the object it names.</summary>
        public string To { get; set; }

        /// <summary>The JSON path of the reference.</summary>
        public string Path { get; set; }
    }

    /// <summary>
    /// A restore plan: plain data, made by <see cref="MtRestorePlanner"/>, shown to a person, then applied step by step.
    /// It serialises to JSON (<see cref="ToJson"/>) so it can be saved, reviewed, sent to another machine and applied
    /// there.
    /// </summary>
    public sealed class MtRestorePlan
    {
        internal static readonly JsonSerializerOptions JsonOptions = new JsonSerializerOptions
        {
            PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
            PropertyNameCaseInsensitive = true,
            WriteIndented = true,
            DefaultIgnoreCondition = JsonIgnoreCondition.Never,
        };

        /// <summary>The format of the plan's JSON.</summary>
        public string FormatVersion { get; set; } = "1.0.0";

        /// <summary>The plan's ID: <c>yyyyMMddTHHmmssZ-&lt;8 hex&gt;</c>.</summary>
        public string PlanId { get; set; }

        /// <summary>The tenant the plan restores into.</summary>
        public string TenantId { get; set; }

        /// <summary>The snapshot the objects are restored from.</summary>
        public string SnapshotId { get; set; }

        /// <summary>When the plan was made (UTC, ISO 8601).</summary>
        public string CreatedAt { get; set; }

        /// <summary>The Maester version that made it.</summary>
        public string MaesterVersion { get; set; }

        /// <summary>Whether missing dependencies may be created.</summary>
        public bool IncludeDependencies { get; set; }

        /// <summary>The plan removes members, owners and other related objects the tenant has but the backup does not (-RemoveAdded).</summary>
        public bool RemoveAdded { get; set; }

        /// <summary>Keys the person mapped: backup key to live key.</summary>
        public Dictionary<string, string> Map { get; set; } = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        /// <summary>The steps, in the order they run (every step after the steps it needs).</summary>
        public List<MtRestoreStep> Steps { get; set; } = new List<MtRestoreStep>();

        /// <summary>The dependency graph between the steps.</summary>
        public List<MtRestoreEdge> Edges { get; set; } = new List<MtRestoreEdge>();

        /// <summary>The permissions the writing steps need.</summary>
        public string[] Permissions { get; set; } = Array.Empty<string>();

        /// <summary>The plan as JSON.</summary>
        public string ToJson() => JsonSerializer.Serialize(this, JsonOptions);

        /// <summary>Reads a plan from JSON.</summary>
        /// <exception cref="FormatException">Not a plan, or a format this version does not read.</exception>
        public static MtRestorePlan FromJson(string json)
        {
            MtRestorePlan plan;
            try
            {
                plan = JsonSerializer.Deserialize<MtRestorePlan>(json, JsonOptions);
            }
            catch (JsonException ex)
            {
                throw new FormatException("Not a restore plan: " + ex.Message, ex);
            }
            if (plan == null || string.IsNullOrEmpty(plan.PlanId) || plan.Steps == null) throw new FormatException("Not a restore plan.");
            if (string.IsNullOrEmpty(plan.FormatVersion) || !plan.FormatVersion.StartsWith("1.", StringComparison.Ordinal))
            {
                throw new FormatException("Restore plan format " + plan.FormatVersion + " is not supported by this version of Maester.");
            }
            // Keys are compared without case, as when the plan was made; the JSON reader builds a case-sensitive map.
            var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            if (plan.Map != null) foreach (var pair in plan.Map) map[pair.Key] = pair.Value;
            plan.Map = map;
            plan.Edges ??= new List<MtRestoreEdge>();
            plan.Permissions ??= Array.Empty<string>();
            foreach (var step in plan.Steps) if (step != null) step.Only ??= Array.Empty<string>();
            return plan;
        }

        /// <summary>The step with the ID, or null.</summary>
        public MtRestoreStep GetStep(string id)
        {
            foreach (var s in Steps) if (string.Equals(s.Id, id, StringComparison.Ordinal)) return s;
            return null;
        }

        /// <summary>
        /// Returns the JSON text with every string value that equals a key in <paramref name="keyMap"/> replaced with
        /// its new key (a key the restore created), and every <c>{ref}</c>-style occurrence inside an <c>@odata.id</c>
        /// or <c>@odata.bind</c> URL replaced too.
        /// </summary>
        public static string ReplaceKeys(string json, IDictionary<string, string> keyMap)
        {
            if (string.IsNullOrEmpty(json) || keyMap == null || keyMap.Count == 0) return json;
            JsonNode node;
            try
            {
                node = JsonNode.Parse(json);
            }
            catch (JsonException)
            {
                return json;
            }
            node = ReplaceIn(node, keyMap);
            return node == null ? "null" : node.ToJsonString();
        }

        /// <summary>Returns the path with every segment that equals a key in <paramref name="keyMap"/> replaced.</summary>
        public static string ReplacePathKeys(string path, IDictionary<string, string> keyMap)
        {
            if (string.IsNullOrEmpty(path) || keyMap == null || keyMap.Count == 0) return path;
            var parts = path.Split('/');
            for (int i = 0; i < parts.Length; i++)
            {
                string decoded = Uri.UnescapeDataString(parts[i]);
                if (keyMap.TryGetValue(decoded, out string to)) parts[i] = Uri.EscapeDataString(to);
            }
            return string.Join("/", parts);
        }

        private static JsonNode ReplaceIn(JsonNode node, IDictionary<string, string> keyMap)
        {
            switch (node)
            {
                case JsonObject o:
                    var names = new List<string>();
                    foreach (var p in o) names.Add(p.Key);
                    foreach (string name in names)
                    {
                        var child = o[name];
                        if (child == null) continue;
                        var replaced = ReplaceIn(child, keyMap);
                        if (!ReferenceEquals(replaced, child))
                        {
                            o[name] = replaced;
                        }
                    }
                    return o;
                case JsonArray a:
                    for (int i = 0; i < a.Count; i++)
                    {
                        var child = a[i];
                        if (child == null) continue;
                        var replaced = ReplaceIn(child, keyMap);
                        if (!ReferenceEquals(replaced, child)) a[i] = replaced;
                    }
                    return a;
                case JsonValue v when v.TryGetValue(out string s):
                    if (keyMap.TryGetValue(s, out string to)) return JsonValue.Create(to);
                    if (s.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
                    {
                        string path = ReplacePathKeys(s, keyMap);
                        if (!string.Equals(path, s, StringComparison.Ordinal)) return JsonValue.Create(path);
                    }
                    return v;
                default:
                    return node;
            }
        }

        /// <summary>A short text view of the plan for a console.</summary>
        public override string ToString()
        {
            var sb = new StringBuilder();
            foreach (var s in Steps)
            {
                sb.Append(s.Id).Append(' ').Append(s.Action).Append(' ').Append(s.Type).Append(' ').Append(s.Name ?? s.Key);
                if (!string.IsNullOrEmpty(s.Reason)) sb.Append(": ").Append(s.Reason);
                sb.AppendLine();
            }
            return sb.ToString();
        }
    }
}
