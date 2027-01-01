using System;
using System.Linq;
using System.Collections.Generic;
using System.Globalization;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Maester.Engine.Backup.Restore
{
    /// <summary>An object to restore: its type and its key in the backup (empty for a singleton).</summary>
    public sealed class MtRestoreTarget
    {
        /// <summary>Creates a target.</summary>
        public MtRestoreTarget(string type, string key) : this(type, key, null) { }

        /// <summary>Creates a target that puts back only some of the object's properties.</summary>
        /// <param name="type">Catalogue type.</param>
        /// <param name="key">Key in the backup.</param>
        /// <param name="properties">Dotted property paths, such as <c>conditions.users.excludeUsers</c>; null or empty for the whole object.</param>
        public MtRestoreTarget(string type, string key, string[] properties)
        {
            Type = type;
            Key = key ?? string.Empty;
            var list = new List<string>();
            foreach (string p in properties ?? Array.Empty<string>())
            {
                string property = MtRestoreCompare.PropertyOf(p);
                if (!string.IsNullOrEmpty(property) && !list.Contains(property)) list.Add(property);
            }
            Properties = list.ToArray();
        }

        /// <summary>Catalogue type.</summary>
        public string Type { get; }

        /// <summary>Key in the backup.</summary>
        public string Key { get; }

        /// <summary>The properties to put back (dotted paths, a list counting as one property); empty for the whole object.</summary>
        public string[] Properties { get; }
    }

    /// <summary>
    /// Reads the live tenant for the planner. The host (PowerShell, Maester.Server, a test) fills in the functions; the
    /// planner never calls Graph itself, so the same planner runs against a tenant, a fixture or an emulated tenant.
    /// </summary>
    public sealed class MtRestoreLiveSource
    {
        /// <summary>
        /// (type, key) to the live object's JSON, or null when it does not exist. The JSON holds the recipe's children
        /// properties as sorted arrays of keys, the way the backup stores them. For a singleton the key is empty.
        /// </summary>
        public Func<string, string, string> GetLive { get; set; }

        /// <summary>(type, key) to the soft-deleted object's JSON, or null when there is none (or it cannot be read).</summary>
        public Func<string, string, string> GetDeleted { get; set; }

        /// <summary>(type, name) to the JSON of each live object with that name. Optional.</summary>
        public Func<string, string, string[]> FindByName { get; set; }

        /// <summary>Type to the JSON of every live object of the type, for -RemoveAdded on a whole type. Optional.</summary>
        public Func<string, string[]> ListLive { get; set; }
    }

    /// <summary>
    /// Makes a restore plan from a backup snapshot: walks the dependencies of the objects asked for, decides for each
    /// object whether it needs no change, an update, an undelete, a create or is blocked, and orders the steps so that
    /// every object comes after what it needs. The plan is data (<see cref="MtRestorePlan"/>); nothing is written.
    /// </summary>
    public sealed class MtRestorePlanner
    {
        private readonly MtBackupStore _store;
        private readonly string _snapshotId;
        private readonly IDictionary<string, MtRestoreRecipe> _recipes;
        private readonly MtRestoreLiveSource _live;
        private readonly Dictionary<string, MtBackupStore.ManifestObject> _index = new Dictionary<string, MtBackupStore.ManifestObject>(StringComparer.Ordinal);
        private readonly Dictionary<string, string> _typeStatus = new Dictionary<string, string>(StringComparer.Ordinal);
        private readonly Dictionary<string, MtRestoreStep> _visited = new Dictionary<string, MtRestoreStep>(StringComparer.Ordinal);
        private readonly HashSet<string> _visiting = new HashSet<string>(StringComparer.Ordinal);
        private readonly Dictionary<string, string> _liveCache = new Dictionary<string, string>(StringComparer.Ordinal);
        // The properties the person chose for an object (type|key), when they chose some.
        private readonly Dictionary<string, string[]> _selection = new Dictionary<string, string[]>(StringComparer.Ordinal);
        private readonly HashSet<string> _wholeSelected = new HashSet<string>(StringComparer.Ordinal);
        private MtRestorePlan _plan;

        /// <summary>Creates a planner for a snapshot of a store.</summary>
        public MtRestorePlanner(MtBackupStore store, string snapshotId, IDictionary<string, MtRestoreRecipe> recipes, MtRestoreLiveSource live)
        {
            _store = store ?? throw new ArgumentNullException(nameof(store));
            _snapshotId = MtBackupStore.ValidateSnapshotId(snapshotId);
            _recipes = recipes ?? throw new ArgumentNullException(nameof(recipes));
            _live = live ?? throw new ArgumentNullException(nameof(live));
            if (_live.GetLive == null) throw new ArgumentException("The live source needs GetLive.", nameof(live));
            using (var doc = JsonDocument.Parse(_store.ReadManifest(_snapshotId)))
            {
                foreach (var o in MtBackupStore.EnumerateManifestObjects(doc.RootElement))
                {
                    _index[IndexKey(o.Type, o.Key)] = o;
                }
                if (doc.RootElement.TryGetProperty("types", out JsonElement types) && types.ValueKind == JsonValueKind.Array)
                {
                    foreach (var t in types.EnumerateArray())
                    {
                        if (t.ValueKind != JsonValueKind.Object || !t.TryGetProperty("type", out JsonElement tn) || tn.ValueKind != JsonValueKind.String) continue;
                        _typeStatus[tn.GetString()] = t.TryGetProperty("status", out JsonElement ts) && ts.ValueKind == JsonValueKind.String ? ts.GetString() : null;
                    }
                }
            }
        }

        /// <summary>Allow creating missing dependencies from the backup (they get new keys).</summary>
        public bool IncludeDependencies { get; set; }

        /// <summary>
        /// Remove related objects (group members and owners, app owners) that the tenant has and the backup does not,
        /// instead of only reporting them. A recipe child without a removePath is never removed.
        /// </summary>
        public bool RemoveAdded { get; set; }

        /// <summary>
        /// Types restored as a whole: with <see cref="RemoveAdded"/>, their live objects that the snapshot does not hold
        /// are removed, when the recipe says how (<see cref="MtRestoreRecipe.Remove"/>).
        /// </summary>
        public HashSet<string> WholeTypes { get; } = new HashSet<string>(StringComparer.Ordinal);

        /// <summary>The run signs in app-only: undeletes Graph allows only with a signed-in user are not planned.</summary>
        public bool AppOnly { get; set; }

        /// <summary>Keys the person mapped: a key in the backup to the key of the live object that replaces it.</summary>
        public Dictionary<string, string> Map { get; } = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        /// <summary>Lineage records: <c>type|old key</c> to the key a restore gave the recreated object.</summary>
        public Dictionary<string, string> Lineage { get; } = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        /// <summary>The Maester version written into the plan.</summary>
        public string MaesterVersion { get; set; }

        /// <summary>Makes the plan for the targets.</summary>
        public MtRestorePlan Plan(MtRestoreTarget[] targets)
        {
            if (targets == null) throw new ArgumentNullException(nameof(targets));
            var now = DateTime.UtcNow;
            _plan = new MtRestorePlan
            {
                PlanId = now.ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture) + "-" + Convert.ToHexString(RandomNumberGenerator.GetBytes(4)).ToLowerInvariant(),
                TenantId = _snapshotId.Substring(17),
                SnapshotId = _snapshotId,
                CreatedAt = now.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture),
                MaesterVersion = MaesterVersion,
                IncludeDependencies = IncludeDependencies,
                RemoveAdded = RemoveAdded,
            };
            foreach (var pair in Map) _plan.Map[pair.Key] = pair.Value;
            _visited.Clear();
            _visiting.Clear();
            _selection.Clear();
            _wholeSelected.Clear();
            WholeTypes.Clear();
            foreach (var target in targets)
            {
                if (target == null) continue;
                bool whole = target.Properties == null || target.Properties.Length == 0;
                if (string.IsNullOrEmpty(target.Key) && _recipes.TryGetValue(target.Type ?? string.Empty, out var all) && !all.Singleton)
                {
                    foreach (var o in _index.Values) if (string.Equals(o.Type, target.Type, StringComparison.Ordinal)) Select(o.Type, o.Key, whole ? null : target.Properties);
                }
                else
                {
                    Select(target.Type, target.Key, whole ? null : target.Properties);
                }
            }
            // An object asked for whole, as well as by some properties, is restored whole.
            foreach (string id in _wholeSelected) _selection.Remove(id);
            foreach (var target in targets)
            {
                if (target == null) continue;
                // No key for a type with many objects: every object of the type in the snapshot.
                if (string.IsNullOrEmpty(target.Key) && _recipes.TryGetValue(target.Type ?? string.Empty, out var whole) && !whole.Singleton)
                {
                    WholeTypes.Add(target.Type);
                    var keys = _index.Values.Where(o => string.Equals(o.Type, target.Type, StringComparison.Ordinal)).Select(o => o.Key).OrderBy(k => k, StringComparer.Ordinal).ToList();
                    foreach (string key in keys)
                    {
                        var each = Visit(target.Type, key, requested: true, neededBy: null);
                        if (each != null) each.Requested = true;
                    }
                    continue;
                }
                var step = Visit(target.Type, target.Key, requested: true, neededBy: null);
                if (step != null) step.Requested = true;
            }
            if (RemoveAdded) foreach (string type in WholeTypes) PlanRemovals(type);
            var permissions = new SortedSet<string>(StringComparer.Ordinal);
            foreach (var step in _plan.Steps)
            {
                if (!step.Writes) continue;
                if (_recipes.TryGetValue(step.Type, out var recipe)) foreach (string p in recipe.Permissions) permissions.Add(p);
            }
            _plan.Permissions = new string[permissions.Count];
            permissions.CopyTo(_plan.Permissions);
            return _plan;
        }

        // The key a related object (a member or owner) the backup names has in the tenant: one this plan creates, then
        // -Map, then the key an earlier restore gave it (lineage, whatever its type).
        private string ChildRef(string key, Dictionary<string, string> keyMap)
        {
            if (keyMap != null && keyMap.TryGetValue(key, out string made)) return made;
            if (Map.TryGetValue(key, out string mapped)) return mapped;
            return MtRestoreLineage.Follow(Lineage, key);
        }

        /// <summary>The object id of the user or service principal the restore runs as: removals that a recipe marks
        /// <c>remove.keepCaller</c> never take its own access away.</summary>
        public string CallerId { get; set; }

        // Adds properties to an object's selection; an object asked for twice, once whole, is restored whole.
        private void Select(string type, string key, string[] properties)
        {
            string id = IndexKey(type, key);
            if (properties == null) { _wholeSelected.Add(id); return; }
            if (_selection.TryGetValue(id, out var had))
            {
                if (had == null) return;
                var merged = new List<string>(had);
                foreach (string p in properties) if (!merged.Contains(p)) merged.Add(p);
                _selection[id] = merged.ToArray();
                return;
            }
            _selection[id] = properties;
        }

        private static string IndexKey(string type, string key) => (type ?? string.Empty) + "|" + (key ?? string.Empty);

        private string LiveKeyOf(string type, string key)
        {
            if (!string.IsNullOrEmpty(key))
            {
                if (Map.TryGetValue(key, out string mapped)) return mapped;
                string current = key;
                for (int i = 0; i < 16 && Lineage.TryGetValue(IndexKey(type, current), out string next); i++) current = next;
                return current;
            }
            return key;
        }

        private string GetLive(string type, string key)
        {
            string cacheKey = IndexKey(type, key);
            if (_liveCache.TryGetValue(cacheKey, out string cached)) return cached;
            string json = _live.GetLive(type, key ?? string.Empty);
            if (string.IsNullOrWhiteSpace(json) || json == "null") json = null;
            _liveCache[cacheKey] = json;
            return json;
        }

        // The backed-up object and its volatile properties, or null when the snapshot does not hold it.
        private (string Json, string[] Volatile, string Name) ReadBackup(string type, string key)
        {
            if (!_index.TryGetValue(IndexKey(type, key), out var entry)) return (null, null, null);
            using (var doc = JsonDocument.Parse(_store.ReadObject(entry.Sha256)))
            {
                var root = doc.RootElement;
                var vol = new List<string>();
                if (root.TryGetProperty("$maester", out JsonElement meta) && meta.TryGetProperty("volatile", out JsonElement v) && v.ValueKind == JsonValueKind.Array)
                {
                    foreach (var item in v.EnumerateArray()) if (item.ValueKind == JsonValueKind.String) vol.Add(item.GetString());
                }
                string json = root.TryGetProperty("object", out JsonElement obj) ? obj.GetRawText() : null;
                return (json, vol.ToArray(), entry.Name);
            }
        }

        private MtRestoreStep NewStep(string type, string key, string name, string action, string reason)
        {
            var step = new MtRestoreStep
            {
                Id = "s" + (_plan.Steps.Count + 1).ToString(CultureInfo.InvariantCulture),
                Type = type,
                Key = key,
                LiveKey = key,
                Name = name,
                Action = action,
                Reason = reason,
                Risk = _recipes.TryGetValue(type, out var r) ? r.Risk : null,
            };
            return step;
        }

        private MtRestoreStep Add(MtRestoreStep step)
        {
            step.Id = "s" + (_plan.Steps.Count + 1).ToString(CultureInfo.InvariantCulture);
            _plan.Steps.Add(step);
            return step;
        }

        private MtRestoreStep Blocked(string type, string key, string name, string reason, bool requested)
        {
            var step = NewStep(type, key, name, MtRestoreAction.Blocked, reason);
            step.Requested = requested;
            return Add(step);
        }

        private static IEnumerable<string> SelectValues(JsonNode root, string path)
        {
            // $.a.b for one value, $.a.b[*] for each value of an array; arrays met on the way are walked.
            string body = path.Substring(2);
            bool each = body.EndsWith("[*]", StringComparison.Ordinal);
            if (each) body = body.Substring(0, body.Length - 3);
            var nodes = new List<JsonNode> { root };
            foreach (string segment in body.Split('.'))
            {
                // $.assignments[*].target.groupId: an array met on the way is walked whether or not the path says [*].
                string part = segment.EndsWith("[*]", StringComparison.Ordinal) ? segment.Substring(0, segment.Length - 3) : segment;
                var next = new List<JsonNode>();
                foreach (var n in nodes)
                {
                    if (n is JsonObject o && o.TryGetPropertyValue(part, out JsonNode child) && child != null) next.Add(child);
                    else if (n is JsonArray a) foreach (var item in a) if (item is JsonObject io && io.TryGetPropertyValue(part, out JsonNode c) && c != null) next.Add(c);
                }
                nodes = next;
            }
            foreach (var n in nodes)
            {
                if (n is JsonArray arr)
                {
                    foreach (var item in arr) if (item is JsonValue iv && iv.TryGetValue(out string s) && !string.IsNullOrEmpty(s)) yield return s;
                }
                else if (n is JsonValue v && v.TryGetValue(out string s) && !string.IsNullOrEmpty(s)) yield return s;
            }
        }

        private MtRestoreStep Visit(string type, string key, bool requested, string neededBy)
        {
            string id = IndexKey(type, key);
            if (_visited.TryGetValue(id, out var done)) return done;
            if (_visiting.Contains(id))
            {
                // A cycle: the second visit is blocked; recipes can mark a link deferrable in a later version.
                return null;
            }

            var backup = ReadBackup(type, key);
            if (!_recipes.TryGetValue(type, out var recipe))
            {
                var s = Blocked(type, key, backup.Name, "There is no restore recipe for " + type + " yet. Start one with New-MtRestoreRecipe -Type " + type + ", or let your AI agent write and test it with the maester-restore-recipe skill (Install-MtAgentSkill); see https://maester.dev/docs/backup/restore#adding-a-restore-recipe.", requested);
                _visited[id] = s;
                return s;
            }
            if (backup.Json == null)
            {
                var s = Blocked(type, key, null, "The snapshot " + _snapshotId + " does not hold this object.", requested);
                _visited[id] = s;
                return s;
            }

            _visiting.Add(id);
            try
            {
                var backupNode = JsonNode.Parse(backup.Json);
                var needs = new List<string>();
                var warnings = new List<string>();
                var keyMap = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
                var edges = new List<(string ToStep, string Path)>();
                string blockedReason = null;

                // With chosen properties of an object in the tenant, only the references in those properties are written,
                // so only they need to exist. A deleted object is restored whole and needs them all.
                string[] chosenOnly = requested && _selection.TryGetValue(IndexKey(type, key), out var chosenProps) && GetLive(type, LiveKeyOf(type, key)) != null
                    ? chosenProps : null;
                foreach (var dep in recipe.DependsOn)
                {
                    if (chosenOnly != null && !MtRestoreCompare.IsSelected(dep.Path, chosenOnly)) continue;
                    foreach (string value in SelectValues(backupNode, dep.Path))
                    {
                        if (Array.Exists(dep.Ignore, x => string.Equals(x, value, StringComparison.OrdinalIgnoreCase))) continue;
                        string depLiveKey = LiveKeyOf(dep.Type, value);
                        if (!string.Equals(depLiveKey, value, StringComparison.OrdinalIgnoreCase))
                        {
                            if (GetLive(dep.Type, depLiveKey) != null) { keyMap[value] = depLiveKey; continue; }
                        }
                        else if (GetLive(dep.Type, value) != null)
                        {
                            continue;
                        }

                        bool restorable = _recipes.ContainsKey(dep.Type) && _index.ContainsKey(IndexKey(dep.Type, value));
                        if (!restorable)
                        {
                            string what = dep.Type + " " + value;
                            if (dep.Optional)
                            {
                                warnings.Add("References " + what + " (" + dep.Path + "), which is not in the tenant and cannot be restored from this backup.");
                                continue;
                            }
                            blockedReason ??= "References " + what + " (" + dep.Path + "), which is not in the tenant and cannot be restored from this backup" +
                                (_recipes.ContainsKey(dep.Type) ? "" : " (no restore recipe for " + dep.Type + ")") +
                                ". Point it at an existing object with -Map @{ '" + value + "' = '<id>' }.";
                            continue;
                        }

                        var depStep = Visit(dep.Type, value, requested: false, neededBy: id);
                        if (depStep == null)
                        {
                            blockedReason ??= "Its dependencies form a cycle through " + dep.Type + " " + value + ".";
                            continue;
                        }
                        if (depStep.Action == MtRestoreAction.Blocked)
                        {
                            blockedReason ??= "Needs " + depStep.Id + " (" + dep.Type + " " + (depStep.Name ?? value) + "), which is blocked.";
                            edges.Add((depStep.Id, dep.Path));
                            continue;
                        }
                        if (depStep.Writes) needs.Add(depStep.Id);
                        edges.Add((depStep.Id, dep.Path));
                        if (!string.Equals(depStep.LiveKey, value, StringComparison.OrdinalIgnoreCase) && depStep.Action != MtRestoreAction.Create) keyMap[value] = depStep.LiveKey;
                    }
                }

                blockedReason ??= BlockedBy(recipe, backupNode) ?? BlockedBy(recipe, GetLiveNode(type, LiveKeyOf(type, key)));
                MtRestoreStep step = blockedReason != null
                    ? NewStep(type, key, backup.Name, MtRestoreAction.Blocked, blockedReason)
                    : Decide(recipe, type, key, backup.Json, backup.Volatile, backup.Name, requested, keyMap, needs, warnings);
                step.Requested = requested;
                step.Needs = needs.ToArray();
                step.Volatile = backup.Volatile ?? Array.Empty<string>();
                warnings.AddRange(_pendingChildWarnings);
                _pendingChildWarnings.Clear();
                if (warnings.Count > 0)
                {
                    var all = new List<string>(step.Warnings ?? Array.Empty<string>());
                    all.AddRange(warnings);
                    step.Warnings = all.ToArray();
                }
                Add(step);
                foreach (var e in edges) _plan.Edges.Add(new MtRestoreEdge { From = step.Id, To = e.ToStep, Path = e.Path });
                _visited[id] = step;
                AddFollowUps(step);
                return step;
            }
            finally
            {
                _visiting.Remove(id);
            }
        }

        private JsonNode GetLiveNode(string type, string key)
        {
            string json = GetLive(type, key);
            return json == null ? null : JsonNode.Parse(json);
        }

        // Leaves out of a write body the values the recipe's omitWhen says the service refuses; returns their warnings.
        private static List<string> Omit(MtRestoreRecipe recipe, JsonObject body)
        {
            var warnings = new List<string>();
            foreach (var o in recipe.OmitWhen)
            {
                if (!body.TryGetPropertyValue(o.Property, out JsonNode v) || v == null) continue;
                if (!string.Equals(MtBackupJson.Canonicalize(v.ToJsonString()), MtBackupJson.Canonicalize(o.Value), StringComparison.Ordinal)) continue;
                body.Remove(o.Property);
                warnings.Add(o.Property + " = " + o.Value + " is not sent" + (string.IsNullOrWhiteSpace(o.Reason) ? "." : ": " + o.Reason));
            }
            return warnings;
        }

        // Removes the live objects of a type that the snapshot does not hold: someone added them after the backup.
        private void PlanRemovals(string type)
        {
            if (!_recipes.TryGetValue(type, out var recipe) || recipe.Remove == null) return;
            if (_live.ListLive == null) throw new InvalidOperationException("The live source cannot list " + type + ", so -RemoveAdded cannot find what was added.");
            var known = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var o in _index.Values)
            {
                if (!string.Equals(o.Type, type, StringComparison.Ordinal)) continue;
                known.Add(o.Key);
                known.Add(LiveKeyOf(type, o.Key));
            }
            // Only a complete read tells what was added: after a skipped, failed or partial read of the type, every object
            // in the tenant would look added (all role assignments, Global Administrators included).
            _typeStatus.TryGetValue(type, out string status);
            if (!string.Equals(status, "complete", StringComparison.Ordinal) || known.Count == 0)
            {
                var guard = NewStep(type, string.Empty, type, MtRestoreAction.Blocked, "Objects added since the backup are not removed.");
                guard.Reason = known.Count == 0 && string.Equals(status, "complete", StringComparison.Ordinal)
                    ? "The snapshot holds no " + type + ", so every one in the tenant would look added. Nothing is removed; remove what should go yourself."
                    : "The snapshot did not read every " + type + " (" + (status ?? "not read") + "), so Maester cannot tell which were added. Nothing is removed; back up the type again and plan from that snapshot.";
                guard.Requested = true;
                Add(guard);
                return;
            }
            var all = new List<(string Key, JsonObject Live)>();
            foreach (string json in _live.ListLive(type) ?? Array.Empty<string>())
            {
                if (!(JsonNode.Parse(json) is JsonObject live) || !(live["id"] is JsonValue idv) || !idv.TryGetValue(out string key) || string.IsNullOrEmpty(key)) continue;
                all.Add((key, live));
            }
            var removing = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var (key, live) in all.OrderBy(x => x.Key, StringComparer.OrdinalIgnoreCase))
            {
                if (known.Contains(key) || _visited.ContainsKey(IndexKey(type, key))) continue;
                // An object the recipe does not restore (a role assignment that comes from a group) is not removed either.
                if (BlockedBy(recipe, live) != null) continue;
                string name = live["displayName"] is JsonValue nv && nv.TryGetValue(out string n) ? n : key;
                var step = NewStep(type, key, name, MtRestoreAction.Remove, "In the tenant but not in the backup, so it was added after the backup: removed (-RemoveAdded).");
                string kept = KeptFromRemoval(recipe, key, live, all, removing, CallerId);
                if (kept != null)
                {
                    step.Action = MtRestoreAction.Blocked;
                    step.Reason = kept;
                }
                else if (!IsSafeRef(key))
                {
                    step.Action = MtRestoreAction.Blocked;
                    step.Reason = "In the tenant but not in the backup, but its key is not one the restore sends; remove it yourself if it should go.";
                }
                else
                {
                    removing.Add(key);
                    step.Requests = new[] { new MtRestoreRequest { Method = "DELETE", Path = recipe.Remove.Path.Replace("{id}", Uri.EscapeDataString(key), StringComparison.Ordinal) } };
                    step.Warnings = new[] { "Removes access or configuration that exists in the tenant now. Check it is not something added on purpose since the backup." };
                }
                step.Requested = true;
                _visited[IndexKey(type, key)] = step;
                Add(step);
            }
        }

        /// <summary>Why an object added since the backup is kept, or null: it grants the identity the restore runs as
        /// (recipe <c>remove.keepCaller</c>), or removing it would leave none of a kind the tenant must keep
        /// (<c>remove.keepLast</c>). <paramref name="removing"/> holds what is already being removed; objects the recipe
        /// blocks (temporary or inherited) do not count as ones that stay.</summary>
        internal static string KeptFromRemoval(MtRestoreRecipe recipe, string key, JsonObject live, IEnumerable<(string Key, JsonObject Live)> all,
            ICollection<string> removing, string callerId)
        {
            var remove = recipe.Remove;
            if (remove == null) return null;
            if (!string.IsNullOrEmpty(remove.KeepCaller))
            {
                if (string.IsNullOrEmpty(callerId))
                {
                    return "Kept: Maester could not tell which identity it is signed in as, so it does not remove " + remove.KeepCaller + " access that may be its own. Remove it yourself if it should go.";
                }
                if (live[remove.KeepCaller] is JsonValue pv && pv.TryGetValue(out string principal) && string.Equals(principal, callerId, StringComparison.OrdinalIgnoreCase))
                {
                    return "Kept: it grants the identity Maester is signed in as, and removing it could lock the restore out. Remove it yourself, signed in as someone else, if it should go.";
                }
            }
            foreach (var k in remove.KeepLast ?? new List<MtRestoreKeepLast>())
            {
                if (!k.Matches(live)) continue;
                bool another = all.Any(o => !string.Equals(o.Key, key, StringComparison.OrdinalIgnoreCase) && !removing.Contains(o.Key) &&
                    k.Matches(o.Live) && BlockedBy(recipe, o.Live) == null);
                if (!another) return "Kept: removing it would leave no permanent " + k.Label + " in the tenant. Remove it yourself once another is assigned, if it should go.";
            }
            return null;
        }

        internal static string BlockedBy(MtRestoreRecipe recipe, JsonNode node)
        {
            if (!(node is JsonObject o)) return null;
            foreach (var b in recipe.BlockWhen)
            {
                JsonNode v = o;
                foreach (string part in b.Property.Split('.'))
                {
                    v = v is JsonObject vo && vo.TryGetPropertyValue(part, out JsonNode next) ? next : null;
                    if (v == null) break;
                }
                if (v == null) continue;
                string have = MtBackupJson.Canonicalize(v.ToJsonString());
                string want = MtBackupJson.Canonicalize(b.Value);
                if (string.Equals(have, want, StringComparison.Ordinal)) return b.Reason;
            }
            return null;
        }

        // Steps that run after the object's own step: the update after an undelete, the children after a create.
        private readonly List<MtRestoreStep> _followUps = new List<MtRestoreStep>();

        private void AddFollowUps(MtRestoreStep owner)
        {
            foreach (var f in _followUps)
            {
                f.Needs = new[] { owner.Id };
                f.Volatile = owner.Volatile;
                f.Requested = owner.Requested;
                Add(f);
                _plan.Edges.Add(new MtRestoreEdge { From = f.Id, To = owner.Id, Path = "$" });
            }
            _followUps.Clear();
        }

        private MtRestoreStep Decide(MtRestoreRecipe recipe, string type, string key, string backupJson, string[] vol, string name,
            bool requested, Dictionary<string, string> keyMap, List<string> needs, List<string> warnings)
        {
            string liveKey = LiveKeyOf(type, key);
            string live = GetLive(type, liveKey);
            string[] only = requested && _selection.TryGetValue(IndexKey(type, key), out var chosen) ? chosen : null;

            if (live != null)
            {
                var step = UpdateOrNoChange(recipe, type, key, liveKey, backupJson, vol, name, live, keyMap,
                    string.Equals(liveKey, key, StringComparison.OrdinalIgnoreCase) ? null : "Restored earlier as " + liveKey + ".", only);
                return step;
            }
            if (only != null && only.Length > 0)
            {
                warnings.Add("Only some properties were chosen, but the object is not in the tenant, so it is restored whole.");
            }

            if (recipe.Singleton)
            {
                return NewStep(type, key, name, MtRestoreAction.Blocked, "The tenant's " + type + " could not be read.");
            }

            if (recipe.Supports("undelete") && _live.GetDeleted != null)
            {
                string deleted = _live.GetDeleted(type, key);
                if (!string.IsNullOrWhiteSpace(deleted) && deleted != "null")
                {
                    if (recipe.Undelete.DelegatedOnly && AppOnly)
                    {
                        warnings.Add("A soft-deleted copy exists, but Graph restores it only for a signed-in admin. Sign in as an admin (Connect-Maester -Restore) to keep its original id; app-only, it is recreated with a new id.");
                    }
                    else
                    {
                        var undo = NewStep(type, key, name, MtRestoreAction.Undelete, "Deleted; restored from the recycle bin with its original id.");
                        undo.Requests = new[] { new MtRestoreRequest { Method = "POST", Path = recipe.Undelete.RestorePath.Replace("{id}", Uri.EscapeDataString(key), StringComparison.Ordinal) } };
                        var after = UpdateOrNoChange(recipe, type, key, key, backupJson, vol, name, deleted, keyMap, "After the undelete.");
                        if (after.Action != MtRestoreAction.NoChange) _followUps.Insert(0, after);
                        return undo;
                    }
                }
            }

            if (!recipe.Supports("create"))
            {
                return NewStep(type, key, name, MtRestoreAction.Blocked, "Deleted, and the recipe for " + type + " cannot create it.");
            }
            if (!requested && !IncludeDependencies)
            {
                return NewStep(type, key, name, MtRestoreAction.Blocked,
                    "Deleted, and needed by an object being restored. Recreate it from the backup with -IncludeDependencies, or point the references at another object with -Map @{ '" + key + "' = '<id>' }.");
            }

            var create = NewStep(type, key, name, MtRestoreAction.Create, requested
                ? "Deleted; recreated from the backup. It gets a new id; references to the old id in this plan are updated."
                : "Needed by an object being restored and deleted; recreated from the backup (-IncludeDependencies).");
            var body = MtRestoreCompare.Normalize(backupJson, recipe, vol, keyMap, withoutChildren: true) as JsonObject ?? new JsonObject();
            foreach (var collection in recipe.Collections)
            {
                if (!collection.CreateInBody) continue;
                var list = MtRestoreCompare.CollectionValue(backupJson, recipe, collection, vol, keyMap);
                if (list.Count > 0) body[collection.Property] = list;
            }
            if (recipe.IsCmdlet && !string.IsNullOrEmpty(name) && !body.ContainsKey(recipe.NameParameter)) body[recipe.NameParameter] = name;
            var omitted = Omit(recipe, body);
            string createSwitch = null;
            if (recipe.State != null && body.TryGetPropertyValue(recipe.State.Property, out JsonNode stateNode))
            {
                // New- takes the state as a switch (-Enabled $false), or not at all.
                string state = stateNode is JsonValue stv && stv.TryGetValue(out string sts) ? sts : null;
                body.Remove(recipe.State.Property);
                if (!string.IsNullOrEmpty(recipe.State.CreateParameter) && state != null)
                {
                    createSwitch = recipe.State.CreateParameter;
                    body[createSwitch] = string.Equals(state, recipe.State.Enabled, StringComparison.OrdinalIgnoreCase);
                }
                else if (state != null)
                {
                    omitted.Add(recipe.State.Property + " is not set when the object is created; the next plan sets it.");
                }
            }
            var requests = new List<MtRestoreRequest>();
            if (recipe.IsCmdlet && recipe.CreateParameters.Length > 0)
            {
                // New- takes fewer parameters than Set-: create with those, then set the rest on the new object.
                var rest = new JsonObject();
                foreach (var p in body.ToList())
                {
                    if (string.Equals(p.Key, recipe.NameParameter, StringComparison.OrdinalIgnoreCase)) continue;
                    if (createSwitch != null && string.Equals(p.Key, createSwitch, StringComparison.Ordinal)) continue;
                    if (recipe.CreateParameters.Any(c => string.Equals(c, p.Key, StringComparison.OrdinalIgnoreCase))) continue;
                    body.Remove(p.Key);
                    if (Array.IndexOf(recipe.CreateOnly, p.Key) < 0) rest[p.Key] = p.Value;
                }
                requests.Add(new MtRestoreRequest { Method = recipe.CreateMethod, Path = recipe.CreateTarget, Body = body.ToJsonString() });
                if (rest.Count > 0 && body[recipe.NameParameter] is JsonValue nv && nv.TryGetValue(out string sentName))
                {
                    rest[recipe.IdentityParameter] = sentName;
                    requests.Add(new MtRestoreRequest { Method = recipe.UpdateMethod, Path = recipe.ItemPath, Body = rest.ToJsonString() });
                }
            }
            else
            {
                requests.Add(new MtRestoreRequest { Method = recipe.CreateMethod, Path = recipe.CreateTarget, Body = body.ToJsonString() });
            }
            create.Requests = requests.ToArray();
            create.LiveKey = null;
            if (recipe.Risk == "high") omitted.Insert(0, "High-risk type: review the body before running; it is created in the state it had in the backup.");
            if (omitted.Count > 0) create.Warnings = omitted.ToArray();
            if (_live.FindByName != null && !string.IsNullOrEmpty(name))
            {
                var found = _live.FindByName(type, name) ?? Array.Empty<string>();
                if (found.Length > 0)
                {
                    var w = new List<string>(create.Warnings ?? Array.Empty<string>())
                    {
                        found.Length + " live object(s) named '" + name + "' exist. If one replaces this object, map it with -Map @{ '" + key + "' = '<id>' } instead of creating a second one.",
                    };
                    create.Warnings = w.ToArray();
                }
            }
            AddChildren(recipe, type, key, name, backupJson, null, keyMap, created: true, vol: vol);
            return create;
        }

        private MtRestoreStep UpdateOrNoChange(MtRestoreRecipe recipe, string type, string key, string liveKey, string backupJson, string[] vol,
            string name, string liveJson, Dictionary<string, string> keyMap, string note, string[] only = null)
        {
            var paths = MtRestoreCompare.Differences(backupJson, liveJson, recipe, vol, keyMap, withoutChildren: true);
            string[] selected = null;
            int left = 0;
            if (only != null && only.Length > 0)
            {
                // Only the properties the person chose: the other differences stay as the tenant has them.
                var all = paths;
                paths = MtRestoreCompare.SelectedDifferences(backupJson, liveJson, recipe, vol, keyMap, only);
                left = Array.FindAll(all, p => !MtRestoreCompare.IsSelected(p, only)).Length;
                selected = Array.FindAll(only, u => Array.Exists(paths, p => MtRestoreCompare.IsSelected(p, new[] { u })));
            }
            MtRestoreStep step;
            if (paths.Length == 0)
            {
                step = NewStep(type, key, name, MtRestoreAction.NoChange, selected == null ? note ?? "The tenant already matches the backup."
                    : "The chosen properties already match the backup" + (left > 0 ? "; " + left + " other difference(s) are left as they are." : "."));
            }
            else if (!recipe.Supports("update"))
            {
                step = NewStep(type, key, name, MtRestoreAction.Blocked, "Differs from the backup, and the recipe for " + type + " cannot update it.");
                step.Properties = paths;
            }
            else
            {
                step = NewStep(type, key, name, MtRestoreAction.Update, (note == null ? "" : note + " ") + "Differs from the backup in " + paths.Length + " place(s)" +
                    (selected == null ? "." : " in the chosen properties" + (left > 0 ? "; " + left + " other difference(s) are left as they are." : ".")));
                step.Properties = paths;
                var normalized = MtRestoreCompare.Normalize(backupJson, recipe, vol, keyMap, withoutChildren: true) as JsonObject ?? new JsonObject();
                if (selected != null)
                {
                    // What the object should become: the live object with only the chosen properties from the backup.
                    var liveNormalized = MtRestoreCompare.Normalize(liveJson, recipe, vol, null, withoutChildren: true) as JsonObject;
                    normalized = MtRestoreCompare.WithSelected(liveNormalized, normalized, selected, JsonNode.Parse(backupJson) as JsonObject);
                    step.Only = selected;
                }
                var body = new JsonObject();
                var warnings = new List<string>();
                bool put = recipe.UpdateMethod == "PUT";
                bool changes = false;
                MtRestoreRequest stateRequest = null;
                foreach (string top in MtRestoreCompare.TopLevel(paths))
                {
                    if (recipe.State != null && string.Equals(top, recipe.State.Property, StringComparison.Ordinal))
                    {
                        // The update cmdlet cannot set the state: Enable- or Disable- does, after it.
                        string wanted = normalized.TryGetPropertyValue(top, out JsonNode sv) && sv is JsonValue svv && svv.TryGetValue(out string svs) ? svs : null;
                        bool? on = string.Equals(wanted, recipe.State.Enabled, StringComparison.OrdinalIgnoreCase) ? true
                            : string.Equals(wanted, recipe.State.Disabled, StringComparison.OrdinalIgnoreCase) ? false : (bool?)null;
                        if (on == null)
                        {
                            warnings.Add(top + " differs, but the backup holds '" + wanted + "', which is neither " + recipe.State.Enabled + " nor " + recipe.State.Disabled + "; it is left as it is.");
                            continue;
                        }
                        changes = true;
                        stateRequest = new MtRestoreRequest { Method = "CMDLET", Path = recipe.StatePath(on.Value), Body = new JsonObject { [recipe.IdentityParameter] = liveKey }.ToJsonString() };
                        continue;
                    }
                    if (Array.IndexOf(recipe.CreateOnly, top) >= 0)
                    {
                        warnings.Add(top + " differs, but it can be set only when the object is created; it is left as it is.");
                        continue;
                    }
                    changes = true;
                    if (!put) body[top] = normalized.TryGetPropertyValue(top, out JsonNode v) && v != null ? JsonNode.Parse(v.ToJsonString()) : null;
                }
                if (put && changes)
                {
                    // A PUT replaces the object: it carries every property the backup holds, except those set only on create.
                    foreach (var p in normalized)
                    {
                        if (Array.IndexOf(recipe.CreateOnly, p.Key) >= 0 && Array.IndexOf(recipe.AlwaysSend, p.Key) < 0) continue;
                        body[p.Key] = p.Value == null ? null : JsonNode.Parse(p.Value.ToJsonString());
                    }
                }
                foreach (string always in recipe.AlwaysSend)
                {
                    if (!body.ContainsKey(always) && normalized.TryGetPropertyValue(always, out JsonNode v) && v != null) body[always] = JsonNode.Parse(v.ToJsonString());
                }
                bool onlyAlwaysSend = !changes;
                if (onlyAlwaysSend)
                {
                    // Nothing an update can change: the warnings say what differs, and the step writes nothing.
                    step.Action = MtRestoreAction.NoChange;
                    step.Reason = "Differs only in properties that can be set when the object is created (" + string.Join(", ", MtRestoreCompare.TopLevel(paths)) + "); an update cannot change them.";
                    step.Properties = Array.Empty<string>();
                }
                else
                {
                    warnings.AddRange(Omit(recipe, body));
                    // A cmdlet names the object it changes in a parameter rather than in the path.
                    var updates = new List<MtRestoreRequest>();
                    if (body.Count > 0 || stateRequest == null)
                    {
                        if (recipe.IsCmdlet && !recipe.Singleton) body[recipe.IdentityParameter] = liveKey;
                        updates.Add(new MtRestoreRequest { Method = recipe.UpdateMethod, Path = recipe.PathFor(liveKey), Body = body.ToJsonString() });
                    }
                    if (stateRequest != null) updates.Add(stateRequest);
                    step.Requests = updates.ToArray();
                }
                if (warnings.Count > 0) step.Warnings = warnings.ToArray();
            }
            step.LiveKey = liveKey;
            step.LiveContentHash = MtRestoreCompare.Hash(liveJson, recipe, vol);
            AddChildren(recipe, type, key, name, backupJson, liveJson, keyMap, created: false, liveKey: liveKey, vol: vol, only: only);
            return step;
        }

        // A related object's key goes into a DELETE path: only a plain id (letters, digits, '-', '_', '.', '@').
        private static bool IsSafeRef(string key)
        {
            if (string.IsNullOrEmpty(key) || key.Length > 256 || key == "." || key == "..") return false;
            foreach (char c in key) if (!(char.IsLetterOrDigit(c) || c == '-' || c == '_' || c == '.' || c == '@')) return false;
            return true;
        }

        private void AddChildren(MtRestoreRecipe recipe, string type, string key, string name, string backupJson, string liveJson,
            Dictionary<string, string> keyMap, bool created, string liveKey = null, string[] vol = null, string[] only = null)
        {
            if (recipe.Children.Length == 0 && recipe.Collections.Length == 0) return;
            // With chosen properties, only the related objects (members, owners) and lists that were chosen.
            string[] chosenTops = only != null && only.Length > 0 ? MtRestoreCompare.TopLevel(only) : null;
            var backupNode = JsonNode.Parse(backupJson) as JsonObject;
            var liveNode = liveJson == null ? null : JsonNode.Parse(liveJson) as JsonObject;
            var requests = new List<MtRestoreRequest>();
            var paths = new List<string>();
            var warnings = new List<string>();
            string parentKey = liveKey ?? key;
            foreach (var child in recipe.Children)
            {
                if (chosenTops != null && Array.IndexOf(chosenTops, child.Property) < 0) continue;
                if (!string.IsNullOrEmpty(child.SkipWhenSet) && backupNode != null && backupNode.TryGetPropertyValue(child.SkipWhenSet, out JsonNode set) && set != null &&
                    !(set is JsonValue sv && sv.TryGetValue(out string ss) && string.IsNullOrEmpty(ss)))
                {
                    continue;
                }
                var want = Keys(backupNode, child.Property);
                var have = liveNode == null ? new SortedSet<string>(StringComparer.OrdinalIgnoreCase) : Keys(liveNode, child.Property);
                foreach (string w in want)
                {
                    string refKey = ChildRef(w, keyMap);
                    if (have.Contains(refKey)) continue;
                    requests.Add(new MtRestoreRequest
                    {
                        Method = "POST",
                        Path = child.AddPath.Replace("{id}", Uri.EscapeDataString(parentKey), StringComparison.Ordinal),
                        Body = child.AddBody.Replace("{ref}", refKey, StringComparison.Ordinal),
                        ContinueOnError = true,
                    });
                    paths.Add(child.Property);
                }
                var extras = new List<string>();
                var wanted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (string w in want) wanted.Add(ChildRef(w, keyMap));
                foreach (string h in have) if (!wanted.Contains(h)) extras.Add(h);
                if (extras.Count == 0) continue;
                if (RemoveAdded && !string.IsNullOrEmpty(child.RemovePath) && !(backupNode != null && backupNode.TryGetPropertyValue(child.Property, out JsonNode listed) && listed is JsonArray))
                {
                    warnings.Add("The backup holds no " + child.Property + " list (its read may have failed), so the " + extras.Count + " " + child.Property + " in the tenant are kept.");
                    continue;
                }
                if (!RemoveAdded || string.IsNullOrEmpty(child.RemovePath))
                {
                    warnings.Add(extras.Count + " " + child.Property + " in the tenant are not in the backup; they are kept." +
                        (!RemoveAdded && !string.IsNullOrEmpty(child.RemovePath) ? " Add -RemoveAdded to remove them." : string.Empty));
                    continue;
                }
                // Removing every owner can leave an object nobody manages: keep one when the backup names none that is live.
                int keep = child.KeepOne && wanted.Count == 0 ? 1 : 0;
                if (keep > 0) warnings.Add("The backup names no " + child.Property + "; one in the tenant (" + extras[0] + ") is kept so the object still has one.");
                for (int i = keep; i < extras.Count; i++)
                {
                    if (!IsSafeRef(extras[i])) { warnings.Add("Not removed, its key is not one the restore sends: " + extras[i]); continue; }
                    requests.Add(new MtRestoreRequest
                    {
                        Method = "DELETE",
                        Path = child.RemovePath.Replace("{id}", Uri.EscapeDataString(parentKey), StringComparison.Ordinal)
                            .Replace("{ref}", Uri.EscapeDataString(extras[i]), StringComparison.Ordinal),
                        ContinueOnError = true,
                    });
                    paths.Add(child.Property);
                }
            }
            foreach (var collection in recipe.Collections)
            {
                if (chosenTops != null && Array.IndexOf(chosenTops, collection.Property) < 0) continue;
                if (created && collection.CreateInBody) continue;
                if (!MtRestoreCompare.HasCollection(backupJson, collection))
                {
                    // An older backup that never read the list says nothing about it: leave the tenant's list alone.
                    if (liveJson != null) warnings.Add("The backup holds no " + collection.Property + " list; the " + collection.Property + " in the tenant are left as they are.");
                    continue;
                }
                var want = MtRestoreCompare.CollectionValue(backupJson, recipe, collection, vol, MergedKeys(keyMap));
                if (liveJson == null && want.Count == 0) continue;
                if (liveJson != null)
                {
                    var have = MtRestoreCompare.CollectionValue(liveJson, recipe, collection, vol);
                    if (string.Equals(MtBackupJson.Canonicalize(want.ToJsonString()), MtBackupJson.Canonicalize(have.ToJsonString()), StringComparison.Ordinal)) continue;
                }
                requests.Add(new MtRestoreRequest
                {
                    Method = collection.Method,
                    Path = collection.Path.Replace("{id}", Uri.EscapeDataString(parentKey), StringComparison.Ordinal),
                    Body = new JsonObject { [collection.BodyProperty] = want }.ToJsonString(),
                });
                paths.Add(collection.Property);
            }
            if (requests.Count == 0 && warnings.Count == 0) return;
            if (requests.Count == 0)
            {
                // Nothing to add; the warning belongs on the object's own step, which the caller is building.
                _pendingChildWarnings.AddRange(warnings);
                return;
            }
            int adds = 0, removes = 0;
            foreach (var r in requests)
            {
                if (string.Equals(r.Method, "DELETE", StringComparison.Ordinal)) removes++;
                else if (r.ContinueOnError) adds++;
            }
            var said = new List<string>();
            if (adds > 0) said.Add("Adds " + adds + " missing related object(s)" + (created ? " to the recreated object" : ""));
            if (removes > 0) said.Add("Removes " + removes + " related object(s) the backup does not have (-RemoveAdded)");
            foreach (var collection in recipe.Collections)
            {
                if (paths.Contains(collection.Property)) said.Add("Writes the backed-up " + collection.Property + " list" + (created ? " to the recreated object" : ""));
            }
            var step = NewStep(type, key, name, MtRestoreAction.Children, string.Join("; ", said) + ".");
            step.Requests = requests.ToArray();
            step.Properties = new List<string>(new SortedSet<string>(paths, StringComparer.Ordinal)).ToArray();
            step.Warnings = warnings.ToArray();
            step.LiveKey = parentKey;
            if (chosenTops != null) step.Only = chosenTops;
            _followUps.Add(step);
        }

        private readonly List<string> _pendingChildWarnings = new List<string>();

        // The object's own key map with the keys the person mapped, as child adds use them.
        private Dictionary<string, string> MergedKeys(Dictionary<string, string> keyMap)
        {
            var merged = new Dictionary<string, string>(Map, StringComparer.OrdinalIgnoreCase);
            foreach (var pair in keyMap) merged[pair.Key] = pair.Value;
            return merged;
        }

        private static SortedSet<string> Keys(JsonObject node, string property)
        {
            var set = new SortedSet<string>(StringComparer.OrdinalIgnoreCase);
            if (node != null && node.TryGetPropertyValue(property, out JsonNode v) && v is JsonArray a)
            {
                foreach (var item in a)
                {
                    if (item is JsonValue iv && iv.TryGetValue(out string s) && !string.IsNullOrEmpty(s)) set.Add(s);
                    else if (item is JsonObject io && io.TryGetPropertyValue("id", out JsonNode idNode) && idNode is JsonValue idv && idv.TryGetValue(out string sid)) set.Add(sid);
                }
            }
            return set;
        }
    }
}
