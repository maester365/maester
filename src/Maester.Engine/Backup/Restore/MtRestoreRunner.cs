using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Maester.Engine.Backup.Restore
{
    /// <summary>What a host's transport returned for one request.</summary>
    public sealed class MtRestoreResponse
    {
        /// <summary>HTTP status.</summary>
        public int Status { get; set; }

        /// <summary>Response body (JSON text), or null.</summary>
        public string Body { get; set; }

        /// <summary>Seconds the service asked to wait (Retry-After), or 0.</summary>
        public int RetryAfterSeconds { get; set; }

        /// <summary>True for a 2xx status.</summary>
        public bool Ok => Status >= 200 && Status < 300;
    }

    /// <summary>The outcome of one step in a run.</summary>
    public sealed class MtRestoreStepResult
    {
        /// <summary>Step ID.</summary>
        public string StepId { get; set; }

        /// <summary>Action of the step.</summary>
        public string Action { get; set; }

        /// <summary>Catalogue type.</summary>
        public string Type { get; set; }

        /// <summary>Display name.</summary>
        public string Name { get; set; }

        /// <summary><c>verified</c>, <c>done</c>, <c>noChange</c>, <c>skipped</c>, <c>failed</c> or <c>verifyFailed</c>.</summary>
        public string Status { get; set; }

        /// <summary>The key the object has in the tenant after the step.</summary>
        public string LiveKey { get; set; }

        /// <summary>What happened, in a sentence.</summary>
        public string Message { get; set; }

        /// <summary>Things that went wrong without stopping the step (a member that no longer exists).</summary>
        public string[] Warnings { get; set; } = Array.Empty<string>();
    }

    /// <summary>The outcome of a run.</summary>
    public sealed class MtRestoreRunResult
    {
        /// <summary>The plan.</summary>
        public string PlanId { get; set; }

        /// <summary><c>succeeded</c> (every step verified or already matching), <c>failed</c> or <c>incomplete</c> (steps left to run).</summary>
        public string Status { get; set; }

        /// <summary>Each step's outcome, in plan order.</summary>
        public List<MtRestoreStepResult> Steps { get; } = new List<MtRestoreStepResult>();

        /// <summary>A sentence for the console, ending with what to run next when something failed.</summary>
        public string Message { get; set; }
    }

    /// <summary>
    /// Runs a restore plan: sends each step's requests through the host's transport, records every step in the plan's
    /// journal in the store, and reads each object back until it matches the backup. A run that stops can be started
    /// again with the same plan, on this or another machine: steps the journal shows as done are not sent again, and
    /// keys that creates gave are taken from the journal. The runner holds the tenant's store lock while it runs.
    /// </summary>
    public sealed class MtRestoreRunner
    {
        private readonly MtBackupStore _store;
        private readonly MtRestorePlan _plan;
        private readonly IDictionary<string, MtRestoreRecipe> _recipes;
        private readonly Func<string, string, string, MtRestoreResponse> _send;
        private readonly Func<string, string, string> _getLive;
        private readonly Dictionary<string, MtBackupStore.ManifestObject> _index = new Dictionary<string, MtBackupStore.ManifestObject>(StringComparer.Ordinal);
        private readonly Dictionary<string, long> _lastWrite = new Dictionary<string, long>(StringComparer.Ordinal);
        private readonly Stopwatch _clock = Stopwatch.StartNew();

        /// <summary>
        /// Creates a runner. <paramref name="send"/> takes (method, path, body) and returns the response; it must not
        /// throw for an HTTP error. <paramref name="getLive"/> takes (type, key) and returns the live object's JSON as
        /// the planner's live source does (children as arrays of keys), read without any cache, or null when it does
        /// not exist.
        /// </summary>
        public MtRestoreRunner(MtBackupStore store, MtRestorePlan plan, IDictionary<string, MtRestoreRecipe> recipes,
            Func<string, string, string, MtRestoreResponse> send, Func<string, string, string> getLive)
        {
            _store = store ?? throw new ArgumentNullException(nameof(store));
            _plan = plan ?? throw new ArgumentNullException(nameof(plan));
            _recipes = recipes ?? throw new ArgumentNullException(nameof(recipes));
            _send = send ?? throw new ArgumentNullException(nameof(send));
            _getLive = getLive ?? throw new ArgumentNullException(nameof(getLive));
            using (var doc = JsonDocument.Parse(_store.ReadManifest(plan.SnapshotId)))
            {
                foreach (var o in MtBackupStore.EnumerateManifestObjects(doc.RootElement)) _index[o.Type + "|" + o.Key] = o;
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

        /// <summary>How long verify keeps reading an object back before it reports a difference. Default 60.</summary>
        public int VerifySeconds { get; set; } = 60;

        /// <summary>Seconds between verify reads. Default 5.</summary>
        public int VerifyIntervalSeconds { get; set; } = 5;

        /// <summary>Times a request that was throttled (429) or failed on the server (5xx) is sent again. Default 3.</summary>
        public int Retries { get; set; } = 3;

        /// <summary>Waits the given milliseconds. Tests replace it so they do not wait.</summary>
        public Action<int> Sleep { get; set; } = ms => System.Threading.Thread.Sleep(ms);

        /// <summary>Called with each journal entry as it is written, for a host's progress display.</summary>
        public Action<MtRestoreJournalEntry> OnEvent { get; set; }

        /// <summary>Only these steps (and none of the others); null or empty for all.</summary>
        public string[] StepIds { get; set; }

        /// <summary>
        /// Runs the plan. Steps already done in the journal are skipped. The run stops at the first step that fails;
        /// the steps after it are left for a later run.
        /// </summary>
        public MtRestoreRunResult Run()
        {
            MtRestoreJournal.SavePlan(_store, _plan);
            using (_store.AcquireLock(_plan.TenantId))
            {
                return RunLocked();
            }
        }

        private MtRestoreRunResult RunLocked()
        {
            var result = new MtRestoreRunResult { PlanId = _plan.PlanId };
            var states = MtRestoreJournal.StepStates(_store, _plan.PlanId);
            var keyMap = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (var step in _plan.Steps)
            {
                if (step.Action == MtRestoreAction.Create && states.TryGetValue(step.Id, out var st) && KeyOk(step.Type, st.NewKey)) keyMap[step.Key] = st.NewKey;
            }
            var only = StepIds == null || StepIds.Length == 0 ? null : new HashSet<string>(StepIds, StringComparer.OrdinalIgnoreCase);
            var outcome = new Dictionary<string, string>(StringComparer.Ordinal);
            Journal(new MtRestoreJournalEntry { Status = "runStarted", Message = only == null ? null : "Steps " + string.Join(", ", StepIds) });
            bool stopped = false;
            string failedStep = null;

            foreach (var step in _plan.Steps)
            {
                var r = new MtRestoreStepResult { StepId = step.Id, Action = step.Action, Type = step.Type, Name = step.Name ?? step.Key, LiveKey = LiveKeyFor(step, keyMap) };
                result.Steps.Add(r);

                if (states.TryGetValue(step.Id, out var prior) && (prior.Status == "verified" || prior.Status == "done"))
                {
                    r.Status = prior.Status;
                    r.Message = "Done in an earlier run (" + prior.At + ").";
                    outcome[step.Id] = prior.Status;
                    continue;
                }
                if (step.Action == MtRestoreAction.NoChange)
                {
                    r.Status = "noChange";
                    r.Message = step.Reason;
                    outcome[step.Id] = "noChange";
                    continue;
                }
                if (step.Action == MtRestoreAction.Blocked)
                {
                    r.Status = "skipped";
                    r.Message = "Blocked: " + step.Reason;
                    outcome[step.Id] = "skipped";
                    continue;
                }
                if (only != null && !only.Contains(step.Id))
                {
                    r.Status = "skipped";
                    r.Message = "Not selected in this run.";
                    outcome[step.Id] = "notSelected";
                    continue;
                }
                if (stopped)
                {
                    r.Status = "skipped";
                    r.Message = "Not run: " + failedStep + " failed.";
                    outcome[step.Id] = "skipped";
                    continue;
                }
                string missing = null;
                foreach (string need in step.Needs ?? Array.Empty<string>())
                {
                    outcome.TryGetValue(need, out string o);
                    if (o != "verified" && o != "done" && o != "noChange") { missing = need; break; }
                }
                if (missing != null)
                {
                    r.Status = "skipped";
                    r.Message = "Not run: it needs " + missing + ", which has not run.";
                    outcome[step.Id] = "skipped";
                    Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "skipped", Message = r.Message });
                    continue;
                }

                RunStep(step, r, keyMap, alreadyCreated: step.Action == MtRestoreAction.Create && prior != null && KeyOk(step.Type, prior.NewKey));
                outcome[step.Id] = r.Status;
                if (r.Status == "failed" || r.Status == "verifyFailed")
                {
                    stopped = true;
                    failedStep = step.Id;
                }
            }

            bool anyLeft = false;
            foreach (var r in result.Steps) if (r.Status == "skipped" && r.Action != MtRestoreAction.Blocked) anyLeft = true;
            bool anyBlocked = _plan.Steps.Exists(s => s.Action == MtRestoreAction.Blocked);
            result.Status = stopped ? "failed" : (anyLeft || anyBlocked ? "incomplete" : "succeeded");
            string diag = "Export-MtRestoreDiagnostic -PlanId " + _plan.PlanId;
            result.Message = result.Status switch
            {
                "succeeded" => "Restore " + _plan.PlanId + " finished: " + (_plan.Steps.Exists(s => s.Only != null && s.Only.Length > 0)
                    ? "the chosen properties match the backup; the others were left as the tenant has them."
                    : "every object matches the backup."),
                "failed" => "Restore " + _plan.PlanId + " stopped at " + failedStep + ". Fix the cause and run Invoke-MtRestore -PlanId " + _plan.PlanId + " again to continue. To get help, run: " + diag,
                _ => "Restore " + _plan.PlanId + " ran, but some steps are blocked or were not run; see Get-MtRestore -PlanId " + _plan.PlanId + ". To get help, run: " + diag,
            };
            Journal(new MtRestoreJournalEntry { Status = "runEnded", Message = result.Status });
            return result;
        }

        private static string LiveKeyFor(MtRestoreStep step, Dictionary<string, string> keyMap)
        {
            if (!string.IsNullOrEmpty(step.Key) && keyMap.TryGetValue(step.Key, out string k)) return k;
            return step.LiveKey ?? step.Key;
        }

        private void RunStep(MtRestoreStep step, MtRestoreStepResult r, Dictionary<string, string> keyMap, bool alreadyCreated)
        {
            if (!_recipes.TryGetValue(step.Type, out var recipe))
            {
                Fail(step, r, "There is no restore recipe for " + step.Type + " in this version of Maester.", null, 0, null);
                return;
            }
            Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "started" });

            // Guard: the tenant must still be as it was when the plan was made.
            if (step.Action == MtRestoreAction.Update && !string.IsNullOrEmpty(step.LiveContentHash))
            {
                string live = TryGetLive(step.Type, LiveKeyFor(step, keyMap), out string readError);
                if (readError != null)
                {
                    Fail(step, r, "Could not read the object before writing it: " + readError, null, 0, null);
                    return;
                }
                if (live == null)
                {
                    Fail(step, r, "The object was deleted after the plan was made. Make a new plan with New-MtRestorePlan.", null, 0, null);
                    return;
                }
                if (!string.Equals(MtRestoreCompare.Hash(live, recipe, step.Volatile), step.LiveContentHash, StringComparison.Ordinal))
                {
                    Fail(step, r, "The object changed in the tenant after the plan was made, so the plan may undo that change. Make a new plan with New-MtRestorePlan.", null, 0, null);
                    return;
                }
            }
            if (step.Action == MtRestoreAction.Undelete && TryGetLive(step.Type, step.Key, out _) != null)
            {
                r.Status = "done";
                r.LiveKey = step.Key;
                r.Message = "Already back in the tenant.";
                Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "done", Message = r.Message });
                return;
            }

            foreach (var request in step.Requests ?? Array.Empty<MtRestoreRequest>())
            {
                string refused = Refused(recipe, step, request, _plan.RemoveAdded);
                if (refused != null)
                {
                    Fail(step, r, refused, request.Method + " " + request.Path, 0, null);
                    return;
                }
            }

            string removal = RemovalRefused(recipe, step, keyMap);
            if (removal != null)
            {
                Fail(step, r, removal, null, 0, null);
                return;
            }

            var warnings = new List<string>();
            string newKey = null;
            // A create an earlier run sent (the journal holds its new key) is not sent again; it is only verified.
            // A cmdlet create's follow-up Set- is still sent, so a resumed step finishes the object.
            var toSend = step.Requests ?? Array.Empty<MtRestoreRequest>();
            if (alreadyCreated) toSend = recipe.IsCmdlet ? toSend.Skip(1).ToArray() : Array.Empty<MtRestoreRequest>();
            var removedRefs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var request in toSend)
            {
                if (KeepsLastOne(recipe, step, request, keyMap, removedRefs, out string kept))
                {
                    warnings.Add(kept);
                    Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "warning", Message = kept, Request = request.Method + " " + request.Path });
                    continue;
                }
                string path = MtRestorePlan.ReplacePathKeys(request.Path, keyMap);
                string body = MtRestorePlan.ReplaceKeys(request.Body, keyMap);
                Throttle(step.Type, recipe.RateLimitPerSecond);
                var response = SendWithRetry(request.Method, path, body);
                if (!response.Ok)
                {
                    // Removing what is already gone leaves the tenant as the plan wants it.
                    if (step.Action == MtRestoreAction.Remove && response.Status == 404) { _removedKeys.Add(step.Key); continue; }
                    if (response.Status == 404 && RecordRemoved(recipe, step, request, removedRefs)) continue;
                    if (request.ContinueOnError)
                    {
                        if (response.Status == 400 && (response.Body ?? string.Empty).IndexOf("already exist", StringComparison.OrdinalIgnoreCase) >= 0) continue;
                        string w = request.Method + " " + path + " returned " + response.Status.ToString(CultureInfo.InvariantCulture) + ": " + ErrorMessage(response.Body);
                        warnings.Add(w);
                        Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "warning", Message = w, Request = request.Method + " " + path, HttpStatus = response.Status, ErrorBody = Trim(response.Body) });
                        continue;
                    }
                    Fail(step, r, (recipe.IsCmdlet ? "The service refused the request: " : "Graph refused the request: ") + ErrorMessage(response.Body), request.Method + " " + path, response.Status, response.Body);
                    return;
                }
                RecordRemoved(recipe, step, request, removedRefs);
                if (step.Action == MtRestoreAction.Remove) _removedKeys.Add(step.Key);
                if (step.Action == MtRestoreAction.Create && newKey == null)
                {
                    // A cmdlet's New- answers with nothing over REST: the new object's key is the name it was given.
                    // A cmdlet object is keyed by its name, unless the recipe names it by another parameter (a SharePoint
                    // site design's Id), which the New- answer holds.
                    newKey = !recipe.IsCmdlet ? ReadId(response.Body)
                        : string.Equals(recipe.IdentityParameter, recipe.NameParameter, StringComparison.Ordinal) || recipe.IdentityParameter == "Identity" ? NameSent(recipe, request.Body)
                        : ReadCmdletRow(response.Body, recipe.IdentityParameter);
                    if (!KeyOk(step.Type, newKey))
                    {
                        Fail(step, r, "The create succeeded but its response holds no id, so later steps cannot refer to it.", request.Method + " " + path, response.Status, response.Body);
                        return;
                    }
                    keyMap[step.Key] = newKey;
                    // Recorded at once: a crash after this point must not create the object a second time.
                    Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "created", NewKey = newKey });
                    MtRestoreJournal.AppendLineage(_store, _plan.TenantId, step.Type, step.Key, newKey, _plan.PlanId);
                }
            }
            r.Warnings = warnings.ToArray();
            r.LiveKey = LiveKeyFor(step, keyMap);

            string verifyProblem = Verify(step, recipe, r.LiveKey, keyMap, warnings, out string[] differing);
            if (verifyProblem == null)
            {
                r.Status = "verified";
                r.Message = step.Action switch
                {
                    MtRestoreAction.Create => "Recreated as " + r.LiveKey + " and read back.",
                    MtRestoreAction.Undelete => "Restored from the recycle bin and read back.",
                    MtRestoreAction.Remove => "Removed and read back: it is no longer in the tenant.",
                    MtRestoreAction.Children => "Related objects written and read back.",
                    _ => "Updated and read back.",
                };
                Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "verified", NewKey = newKey, Message = warnings.Count == 0 ? null : warnings.Count + " warning(s)" });
            }
            else
            {
                r.Status = "verifyFailed";
                r.Message = verifyProblem;
                Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "verifyFailed", NewKey = newKey, Message = verifyProblem, Properties = differing });
            }
        }

        private string Verify(MtRestoreStep step, MtRestoreRecipe recipe, string liveKey, Dictionary<string, string> keyMap, List<string> warnings, out string[] differing)
        {
            differing = Array.Empty<string>();
            string backupJson = ReadBackup(step.Type, step.Key);
            long deadline = _clock.ElapsedMilliseconds + Math.Max(0, VerifySeconds) * 1000L;
            while (true)
            {
                string live = TryGetLive(step.Type, liveKey, out string readError);
                string problem;
                if (readError != null)
                {
                    problem = "Could not read the object back after the write: " + readError;
                }
                else if (step.Action == MtRestoreAction.Remove)
                {
                    if (live == null) return null;
                    problem = "Read back after the removal, the object is still in the tenant.";
                }
                else if (live == null)
                {
                    problem = "Read back after the write, the object is not in the tenant.";
                }
                else if (step.Action == MtRestoreAction.Undelete)
                {
                    return null;
                }
                else if (step.Action == MtRestoreAction.Children)
                {
                    var missingChildren = MissingChildren(recipe, backupJson, live, keyMap, step.Only);
                    var stillThere = StillPresent(recipe, step, live, warnings);
                    var lists = new List<string>();
                    foreach (string c in MtRestoreCompare.CollectionDifferences(backupJson, live, recipe, step.Volatile, keyMap))
                    {
                        if (Array.IndexOf(step.Properties ?? Array.Empty<string>(), c) >= 0) lists.Add(c);
                    }
                    var all = new List<string>(missingChildren);
                    all.AddRange(lists);
                    all.AddRange(stillThere);
                    differing = all.ToArray();
                    if (differing.Length == 0) return null;
                    var parts = new List<string>();
                    if (missingChildren.Length > 0) parts.Add(missingChildren.Length + " related object(s) are still missing: " + string.Join(", ", missingChildren));
                    if (lists.Count > 0) parts.Add("the " + string.Join(", ", lists) + " list(s) still differ from the backup");
                    if (stillThere.Count > 0) parts.Add(stillThere.Count + " removed related object(s) are still there: " + string.Join(", ", stillThere));
                    problem = "Read back after the write, " + string.Join("; ", parts) + ".";
                }
                else
                {
                    // A step that puts back chosen properties checks only those: the rest were left as they are.
                    bool chosen = step.Only != null && step.Only.Length > 0;
                    differing = chosen
                        ? MtRestoreCompare.SelectedDifferences(backupJson, live, recipe, step.Volatile, keyMap, step.Only)
                        : MtRestoreCompare.Differences(backupJson, live, recipe, step.Volatile, keyMap, withoutChildren: true);
                    var relevant = new List<string>();
                    foreach (string p in differing)
                    {
                        string top = MtRestoreCompare.TopLevel(new[] { p })[0];
                        if (step.Action == MtRestoreAction.Update && Array.IndexOf(recipe.CreateOnly, top) >= 0) continue;
                        relevant.Add(p);
                    }
                    differing = relevant.ToArray();
                    if (differing.Length == 0) return null;
                    problem = "Read back after the write, the object still differs from the backup in " + string.Join(", ", differing) + ". Graph may have changed or refused these values.";
                }
                if (_clock.ElapsedMilliseconds >= deadline) return problem;
                Sleep(Math.Max(0, VerifyIntervalSeconds) * 1000);
                if (VerifyIntervalSeconds <= 0 && _clock.ElapsedMilliseconds < deadline) return problem;
            }
        }

        // A plan is data that may come from another machine, so each request must be one its recipe can make: a PATCH of
        // the object, a POST to the list, the recycle bin's restore or a child's add path (and its remove path when the
        // plan was made with -RemoveAdded), and nothing else.
        private static string Refused(MtRestoreRecipe recipe, MtRestoreStep step, MtRestoreRequest request, bool removeAdded)
        {
            // Methods are matched as written: a plan from the planner holds them in capitals, so "delete" is refused.
            string method = request.Method ?? string.Empty;
            string path = request.Path ?? string.Empty;
            if (path.IndexOf("..", StringComparison.Ordinal) >= 0 || path.IndexOf('?') >= 0 || path.IndexOf('#') >= 0 || path.IndexOf("://", StringComparison.Ordinal) >= 0)
            {
                return "The plan holds a request with a path the restore does not send: " + path;
            }
            var allowed = new List<(string Method, string Template)>();
            switch (step.Action)
            {
                case MtRestoreAction.Update:
                    allowed.Add((recipe.UpdateMethod, recipe.ItemPath));
                    if (recipe.State != null)
                    {
                        allowed.Add(("CMDLET", recipe.StatePath(true)));
                        allowed.Add(("CMDLET", recipe.StatePath(false)));
                    }
                    break;
                case MtRestoreAction.Create:
                    allowed.Add((recipe.CreateMethod, recipe.CreateTarget));
                    // A cmdlet create with createParameters sets the rest on the object it just made.
                    if (recipe.IsCmdlet && recipe.CreateParameters.Length > 0 && !recipe.Singleton) allowed.Add((recipe.UpdateMethod, recipe.ItemPath));
                    break;
                case MtRestoreAction.Remove:
                    // A removal is sent only when the plan was made with -RemoveAdded.
                    if (removeAdded && recipe.Remove != null) allowed.Add(("DELETE", recipe.Remove.Path));
                    break;
                case MtRestoreAction.Undelete:
                    if (recipe.Undelete != null)
                    {
                        allowed.Add(("POST", recipe.Undelete.RestorePath));
                    }
                    break;
                case MtRestoreAction.Children:
                    foreach (var c in recipe.Children)
                    {
                        allowed.Add(("POST", c.AddPath));
                        // A removal is sent only when the plan was made with -RemoveAdded.
                        if (removeAdded && !string.IsNullOrEmpty(c.RemovePath)) allowed.Add(("DELETE", c.RemovePath));
                    }
                    foreach (var c in recipe.Collections)
                    {
                        allowed.Add((c.Method, c.Path));
                    }
                    break;
                default:
                    break;
            }
            if (recipe.IsCmdlet && step.Action == MtRestoreAction.Create && !recipe.Singleton && string.Equals(path, recipe.ItemPath, StringComparison.Ordinal))
            {
                // The follow-up Set- must name the object the step's New- creates.
                var first = step.Requests?.FirstOrDefault();
                bool firstCreates = first != null && !first.ContinueOnError && first != request &&
                    string.Equals(first.Method, recipe.CreateMethod, StringComparison.Ordinal) && Matches(recipe.ListPath, first.Path ?? string.Empty);
                string created = firstCreates ? NameSent(recipe, first.Body) : null;
                if (created == null || !CmdletNames(recipe, request, created))
                {
                    return "The plan holds a " + path + " request for another object than the one " + step.Type + " " + step.Key + " creates. Make a new plan with New-MtRestorePlan.";
                }
            }
            if (recipe.IsCmdlet && !CmdletParametersAllowed(recipe, request))
            {
                return "The plan holds a " + path + " request with a parameter the recipe for " + step.Type + " never writes. Make a new plan with New-MtRestorePlan.";
            }
            if (recipe.IsCmdlet && step.Action == MtRestoreAction.Update && !recipe.Singleton && !CmdletTargets(recipe, step, request))
            {
                return "The plan holds a " + path + " request for another object than " + step.Type + " " + step.Key + ". Make a new plan with New-MtRestorePlan.";
            }
            foreach (var (m, template) in allowed)
            {
                if (m == method && Matches(template, path)) return null;
            }
            return "The plan holds a request that the recipe for " + step.Type + " does not make (" + method + " " + path + "). Make a new plan with New-MtRestorePlan.";
        }

        // The named property of the first row a cmdlet answered with ({"value":[row]}), or null.
        private static string ReadCmdletRow(string body, string property)
        {
            try
            {
                var rows = string.IsNullOrEmpty(body) ? null : (JsonNode.Parse(body) as JsonObject)?["value"] as JsonArray;
                if (rows == null || rows.Count == 0) return null;
                return rows[0]?[property] is JsonValue v && v.TryGetValue(out string s) && !string.IsNullOrEmpty(s) ? s : null;
            }
            catch (System.Text.Json.JsonException) { return null; }
        }

        // A cmdlet request may only carry the recipe's writable properties, its identity and name, and the state's create
        // parameter: a hand-edited plan cannot write a setting the recipe leaves out (a SharePoint IP allow list).
        private static bool CmdletParametersAllowed(MtRestoreRecipe recipe, MtRestoreRequest request)
        {
            JsonObject body;
            try { body = string.IsNullOrEmpty(request.Body) ? null : JsonNode.Parse(request.Body) as JsonObject; }
            catch (System.Text.Json.JsonException) { return false; }
            if (body == null) return string.IsNullOrEmpty(request.Body);
            try
            {
                foreach (var p in body)
                {
                    if (Array.IndexOf(recipe.Writable, p.Key) >= 0) continue;
                    if (string.Equals(p.Key, recipe.IdentityParameter, StringComparison.Ordinal) || string.Equals(p.Key, recipe.NameParameter, StringComparison.Ordinal)) continue;
                    if (recipe.State != null && string.Equals(p.Key, recipe.State.CreateParameter, StringComparison.Ordinal)) continue;
                    return false;
                }
            }
            // A body that names one parameter twice is refused like any other the recipe never writes.
            catch (ArgumentException) { return false; }
            return true;
        }

        // A cmdlet update must name the step's own object in its identity parameter.
        private static bool CmdletTargets(MtRestoreRecipe recipe, MtRestoreStep step, MtRestoreRequest request) =>
            CmdletNames(recipe, request, step.LiveKey ?? step.Key);

        private static bool CmdletNames(MtRestoreRecipe recipe, MtRestoreRequest request, string expected)
        {
            JsonObject body;
            try { body = string.IsNullOrEmpty(request.Body) ? null : JsonNode.Parse(request.Body) as JsonObject; }
            catch (System.Text.Json.JsonException) { return false; }
            // One identity only: a second key that differs only in case could name another object downstream.
            if (body != null && body.Count(p => string.Equals(p.Key, recipe.IdentityParameter, StringComparison.OrdinalIgnoreCase)) != 1) return false;
            if (body == null || !body.TryGetPropertyValue(recipe.IdentityParameter, out JsonNode id) || !(id is JsonValue v) || !v.TryGetValue(out string target)) return false;
            return string.Equals(target, expected, StringComparison.Ordinal);
        }

        private static bool Matches(string template, string path)
        {
            if (string.IsNullOrEmpty(template)) return false;
            var t = template.Split('/');
            var p = path.Split('/');
            if (t.Length != p.Length) return false;
            for (int i = 0; i < t.Length; i++)
            {
                if (t[i] == "{id}" || t[i] == "{ref}")
                {
                    // An id segment must decode to an id, so an encoded "." or ".." cannot move the path.
                    string decoded;
                    try { decoded = Uri.UnescapeDataString(p[i]); }
                    catch (UriFormatException) { return false; }
                    if (decoded == "." || !IsSafeKey(decoded))
                    {
                        return false;
                    }
                    continue;
                }
                if (!string.Equals(t[i], p[i], StringComparison.OrdinalIgnoreCase)) return false;
            }
            return true;
        }

        private string GetLive(string type, string key)
        {
            string json = _getLive(type, key ?? string.Empty);
            return string.IsNullOrWhiteSpace(json) || json.Trim() == "null" ? null : json;
        }

        // A read that failed (the host threw): the message, and null for the object.
        private string TryGetLive(string type, string key, out string error)
        {
            error = null;
            try
            {
                return GetLive(type, key);
            }
            catch (Exception ex)
            {
                error = ex.InnerException?.Message ?? ex.Message;
                return null;
            }
        }

        // The related objects this step removed (-RemoveAdded) that the tenant still lists. Only a removal skipped on
        // purpose (the last owner) is excused: one Graph refused stays failed, so the step can be run again.
        private const string KeptPrefix = "Not removed: ";

        private static List<string> StillPresent(MtRestoreRecipe recipe, MtRestoreStep step, string liveJson, List<string> warnings)
        {
            var still = new List<string>();
            var l = JsonNode.Parse(liveJson) as JsonObject;
            foreach (var request in step.Requests ?? Array.Empty<MtRestoreRequest>())
            {
                if (!string.Equals(request.Method, "DELETE", StringComparison.Ordinal)) continue;
                if (warnings != null && warnings.Exists(w => w.StartsWith(KeptPrefix, StringComparison.Ordinal) && w.IndexOf(request.Path, StringComparison.Ordinal) >= 0)) continue;
                foreach (var child in recipe.Children)
                {
                    if (string.IsNullOrEmpty(child.RemovePath) || !Matches(child.RemovePath, request.Path)) continue;
                    string refKey = RefSegment(child.RemovePath, request.Path);
                    if (refKey != null && Keys(l, child.Property).Contains(refKey)) still.Add(child.Property + "/" + refKey);
                }
            }
            return still;
        }

        // A related object this step removed, or found already gone, as property/key: removing a member is not
        // removing the same object as an owner.
        private static bool RecordRemoved(MtRestoreRecipe recipe, MtRestoreStep step, MtRestoreRequest request, HashSet<string> removed)
        {
            if (step.Action != MtRestoreAction.Children || !string.Equals(request.Method, "DELETE", StringComparison.Ordinal)) return false;
            bool any = false;
            foreach (var child in recipe.Children)
            {
                if (string.IsNullOrEmpty(child.RemovePath) || !Matches(child.RemovePath, request.Path)) continue;
                string refKey = RefSegment(child.RemovePath, request.Path);
                if (refKey == null) continue;
                removed.Add(child.Property + "/" + refKey);
                any = true;
            }
            return any;
        }

        // A child the recipe always keeps one of (a group's owners): the tenant is read just before each removal, and the
        // last one is not removed, even when the plan expected an owner from the backup to be added first and that failed.
        private bool KeepsLastOne(MtRestoreRecipe recipe, MtRestoreStep step, MtRestoreRequest request, Dictionary<string, string> keyMap, HashSet<string> removed, out string warning)
        {
            warning = null;
            if (step.Action != MtRestoreAction.Children || !string.Equals(request.Method, "DELETE", StringComparison.Ordinal)) return false;
            foreach (var child in recipe.Children)
            {
                if (!child.KeepOne || string.IsNullOrEmpty(child.RemovePath) || !Matches(child.RemovePath, request.Path)) continue;
                // The object the DELETE goes to, after keys this run made are filled in, not the plan's LiveKey.
                string parent = IdSegment(child.RemovePath, MtRestorePlan.ReplacePathKeys(request.Path, keyMap));
                string readError = "The removal names no object.";
                string live = parent == null ? null : TryGetLive(step.Type, parent, out readError);
                var node = live == null ? null : JsonNode.Parse(live) as JsonObject;
                if (readError == null && node != null)
                {
                    // A read can still list what this step just removed, so those do not count.
                    string target = RefSegment(child.RemovePath, request.Path);
                    var others = Keys(node, child.Property);
                    others.Remove(target ?? string.Empty);
                    others.RemoveWhere(k => removed.Contains(child.Property + "/" + k));
                    if (others.Count > 0) return false;
                    warning = KeptPrefix + request.Path + " would leave no " + child.Property + ", so this one is kept.";
                    return true;
                }
                // Not read: kept to be safe, but the removal is not done, so verification still counts it.
                warning = "Not sent: " + request.Path + " was kept because the " + child.Property + " could not be read first (" + (readError ?? "no answer") + ").";
                return true;
            }
            return false;
        }

        // The keys a step's own object may have in a path: its backup key, the key -Map points it at, and the keys
        // earlier restores gave it (lineage). A plan edited to name another object is refused.
        private HashSet<string> ParentKeys(MtRestoreStep step)
        {
            var keys = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { step.Key ?? string.Empty };
            if (!string.IsNullOrEmpty(step.Key) && _plan.Map != null && _plan.Map.TryGetValue(step.Key, out string mapped)) { keys.Add(mapped); return keys; }
            _lineage ??= MtRestoreJournal.ReadLineage(_store, _plan.TenantId);
            string current = step.Key;
            for (int i = 0; i < 16 && current != null && _lineage.TryGetValue(step.Type + "|" + current, out string next); i++) { keys.Add(next); current = next; }
            return keys;
        }

        private Dictionary<string, string> _lineage;
        private readonly Dictionary<string, string> _typeStatus = new Dictionary<string, string>(StringComparer.Ordinal);

        // The key a backup reference has in the tenant: a create this restore made first, then -Map, as the planner does.
        private string ResolveRef(string key, Dictionary<string, string> keyMap)
        {
            if (keyMap != null && keyMap.TryGetValue(key, out string made)) return made;
            if (_plan.Map != null && _plan.Map.TryGetValue(key, out string mapped)) return mapped;
            _lineage ??= MtRestoreJournal.ReadLineage(_store, _plan.TenantId);
            return MtRestoreLineage.Follow(_lineage, key);
        }

        // A plan on disk can be edited, so each removal is checked against the backup before anything is sent: a remove
        // step deletes only its own object, and only one the snapshot does not hold; a children step removes only
        // related objects the backup does not list, from its own object.
        // The planner's keepCaller and keepLast checks again, on the tenant as it is now: the plan may have been edited, or
        // another administrator removed since the plan was made.
        private string KeptNow(MtRestoreRecipe recipe, MtRestoreStep step)
        {
            var remove = recipe.Remove;
            if (remove == null || (string.IsNullOrEmpty(remove.KeepCaller) && (remove.KeepLast == null || remove.KeepLast.Count == 0))) return null;
            string error;
            string json = TryGetLive(step.Type, step.Key, out error);
            if (error != null) return "Not removed: Maester could not read it first to check it is safe to remove (" + error + ").";
            if (!(json != null && JsonNode.Parse(json) is JsonObject live)) return null;
            var all = new List<(string Key, JsonObject Live)>();
            if (remove.KeepLast != null && remove.KeepLast.Any(k => k.Matches(live)))
            {
                if (ListLive == null) return "Not removed: Maester cannot list every " + step.Type + " to check another stays.";
                try
                {
                    foreach (string item in ListLive(step.Type) ?? Array.Empty<string>())
                    {
                        if (JsonNode.Parse(item) is JsonObject o && o["id"] is JsonValue idv && idv.TryGetValue(out string id) && !string.IsNullOrEmpty(id)) all.Add((id, o));
                    }
                }
                catch (Exception ex)
                {
                    return "Not removed: Maester could not list every " + step.Type + " to check another stays (" + (ex.InnerException?.Message ?? ex.Message) + ").";
                }
            }
            return MtRestorePlanner.KeptFromRemoval(recipe, step.Key, live, all, _removedKeys, CallerId);
        }

        /// <summary>Lists every live object of a type (as the planner's live source does), for the checks a recipe's
        /// <c>remove.keepLast</c> asks for before a removal.</summary>
        public Func<string, string[]> ListLive { get; set; }

        /// <summary>The object id of the identity the restore runs as, for a recipe's <c>remove.keepCaller</c>.</summary>
        public string CallerId { get; set; }

        private readonly HashSet<string> _removedKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        private string RemovalRefused(MtRestoreRecipe recipe, MtRestoreStep step, Dictionary<string, string> keyMap)
        {
            const string Tail = " The plan may have been changed after it was made. Make a new plan with New-MtRestorePlan.";
            if (step.Action == MtRestoreAction.Remove)
            {
                if (string.IsNullOrEmpty(step.Key) || _index.ContainsKey(step.Type + "|" + step.Key))
                {
                    return "The step removes an object that is in the backup." + Tail;
                }
                // Nor one a backed-up object became through -Map or an earlier restore.
                foreach (string indexed in _index.Keys)
                {
                    if (!indexed.StartsWith(step.Type + "|", StringComparison.Ordinal)) continue;
                    string backupKey = indexed.Substring(step.Type.Length + 1);
                    if (string.Equals(ResolveRef(backupKey, null), step.Key, StringComparison.OrdinalIgnoreCase))
                    {
                        return "The step removes the object that " + backupKey + " in the backup is now." + Tail;
                    }
                }
                // As the planner: only a complete, non-empty read of the type tells what was added.
                _typeStatus.TryGetValue(step.Type, out string status);
                string prefix = step.Type + "|";
                if (!string.Equals(status, "complete", StringComparison.Ordinal) || !_index.Keys.Any(k => k.StartsWith(prefix, StringComparison.Ordinal)))
                {
                    return "The step removes an object, but the snapshot did not read every " + step.Type + ", so it cannot tell what was added." + Tail;
                }
                foreach (var request in step.Requests ?? Array.Empty<MtRestoreRequest>())
                {
                    if (!string.Equals(IdSegment(recipe.Remove?.Path, request.Path), step.Key, StringComparison.OrdinalIgnoreCase))
                    {
                        return "The step removes another object than its own." + Tail;
                    }
                }
                return KeptNow(recipe, step);
            }
            if (step.Action != MtRestoreAction.Children) return null;
            JsonObject backup = null;
            foreach (var request in step.Requests ?? Array.Empty<MtRestoreRequest>())
            {
                if (!string.Equals(request.Method, "DELETE", StringComparison.Ordinal)) continue;
                foreach (var child in recipe.Children)
                {
                    if (string.IsNullOrEmpty(child.RemovePath) || !Matches(child.RemovePath, request.Path)) continue;
                    string id = IdSegment(child.RemovePath, request.Path);
                    if (id == null || !ParentKeys(step).Contains(id))
                    {
                        return "The step removes related objects from another object than its own." + Tail;
                    }
                    backup ??= JsonNode.Parse(ReadBackup(step.Type, step.Key)) as JsonObject ?? new JsonObject();
                    // A backup that holds no list (its read failed) says nothing about what was added.
                    if (!(backup.TryGetPropertyValue(child.Property, out JsonNode list) && list is JsonArray))
                    {
                        return "The step removes " + child.Property + ", but the backup holds no " + child.Property + " list to compare with." + Tail;
                    }
                    string refKey = RefSegment(child.RemovePath, request.Path);
                    foreach (string listed in Keys(backup, child.Property))
                    {
                        string mapped = ResolveRef(listed, keyMap);
                        if (string.Equals(refKey, listed, StringComparison.OrdinalIgnoreCase) || string.Equals(refKey, mapped, StringComparison.OrdinalIgnoreCase))
                        {
                            return "The step removes " + child.Property + " " + refKey + ", which the backup lists." + Tail;
                        }
                    }
                }
            }
            return null;
        }

        private static string IdSegment(string template, string path)
        {
            if (string.IsNullOrEmpty(template) || string.IsNullOrEmpty(path)) return null;
            var t = template.Split('/');
            var p = path.Split('/');
            if (t.Length != p.Length) return null;
            for (int i = 0; i < t.Length; i++)
            {
                if (t[i] == "{id}") return Uri.UnescapeDataString(p[i]);
            }
            return null;
        }

        private static string RefSegment(string template, string path)
        {
            var t = template.Split('/');
            var p = path.Split('/');
            for (int i = 0; i < t.Length && i < p.Length; i++)
            {
                if (t[i] == "{ref}") return Uri.UnescapeDataString(p[i]);
            }
            return null;
        }

        private string[] MissingChildren(MtRestoreRecipe recipe, string backupJson, string liveJson, Dictionary<string, string> keyMap, string[] only = null)
        {
            var b = JsonNode.Parse(backupJson) as JsonObject;
            var l = JsonNode.Parse(liveJson) as JsonObject;
            var missing = new List<string>();
            foreach (var child in recipe.Children)
            {
                // A step for chosen related objects (members, not owners) checks only those.
                if (only != null && only.Length > 0 && Array.IndexOf(only, child.Property) < 0) continue;
                if (!string.IsNullOrEmpty(child.SkipWhenSet) && b != null && b.TryGetPropertyValue(child.SkipWhenSet, out JsonNode set) && set != null &&
                    !(set is JsonValue sv && sv.TryGetValue(out string ss) && string.IsNullOrEmpty(ss)))
                {
                    continue;
                }
                var have = Keys(l, child.Property);
                foreach (string want in Keys(b, child.Property))
                {
                    string k = ResolveRef(want, keyMap);
                    if (!have.Contains(k)) missing.Add(child.Property + "/" + k);
                }
            }
            return missing.ToArray();
        }

        private static HashSet<string> Keys(JsonObject node, string property)
        {
            var set = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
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

        private string ReadBackup(string type, string key)
        {
            if (!_index.TryGetValue(type + "|" + (key ?? string.Empty), out var entry)) return "{}";
            using (var doc = JsonDocument.Parse(_store.ReadObject(entry.Sha256)))
            {
                return doc.RootElement.TryGetProperty("object", out JsonElement obj) ? obj.GetRawText() : "{}";
            }
        }

        private MtRestoreResponse SendWithRetry(string method, string path, string body)
        {
            for (int attempt = 0; ; attempt++)
            {
                MtRestoreResponse response;
                try
                {
                    response = _send(method, path, body) ?? new MtRestoreResponse { Status = 0, Body = "{\"error\":{\"message\":\"The transport returned nothing.\"}}" };
                }
                catch (Exception ex)
                {
                    response = new MtRestoreResponse { Status = 0, Body = new JsonObject { ["error"] = new JsonObject { ["message"] = ex.Message } }.ToJsonString() };
                }
                bool retry = response.Status == 429 || response.Status >= 500 || response.Status == 0;
                if (!retry || attempt >= Retries) return response;
                int wait = response.RetryAfterSeconds > 0 ? response.RetryAfterSeconds : (int)Math.Pow(2, attempt + 1);
                Sleep(Math.Min(wait, 120) * 1000);
            }
        }

        private void Throttle(string type, double perSecond)
        {
            if (perSecond <= 0) return;
            long gap = (long)Math.Ceiling(1000 / perSecond);
            if (_lastWrite.TryGetValue(type, out long last))
            {
                long wait = last + gap - _clock.ElapsedMilliseconds;
                if (wait > 0) Sleep((int)wait);
            }
            _lastWrite[type] = _clock.ElapsedMilliseconds;
        }

        private void Fail(MtRestoreStep step, MtRestoreStepResult r, string message, string request, int status, string body)
        {
            r.Status = "failed";
            r.Message = message;
            Journal(new MtRestoreJournalEntry { StepId = step.Id, Status = "failed", Message = message, Request = request, HttpStatus = status, ErrorBody = Trim(body) });
        }

        private void Journal(MtRestoreJournalEntry entry)
        {
            MtRestoreJournal.Append(_store, _plan.PlanId, entry);
            OnEvent?.Invoke(entry);
        }

        // A key from a response or the journal goes into later paths, so it may hold only the characters ids use.
        // A Graph key goes into a path, so it must be a plain id; a cmdlet key (an Exchange name) only goes into a JSON
        // parameter, so it may hold spaces and other printable characters.
        private bool KeyOk(string type, string key)
        {
            if (_recipes.TryGetValue(type, out var recipe) && recipe.IsCmdlet)
            {
                return !string.IsNullOrEmpty(key) && key.Length <= 256 && !key.Any(char.IsControl);
            }
            return IsSafeKey(key);
        }

        private static string NameSent(MtRestoreRecipe recipe, string body)
        {
            try { return (JsonNode.Parse(body ?? "{}") as JsonObject)?[recipe.NameParameter]?.GetValue<string>(); }
            catch (Exception ex) when (ex is JsonException || ex is InvalidOperationException || ex is FormatException) { return null; }
        }

        private static bool IsSafeKey(string key)
        {
            if (string.IsNullOrEmpty(key) || key.Length > 256 || key.Contains("..", StringComparison.Ordinal)) return false;
            foreach (char c in key)
            {
                if (!(char.IsAsciiLetterOrDigit(c) || c == '-' || c == '_' || c == '.' || c == ':')) return false;
            }
            return true;
        }

        private static string ReadId(string body)
        {
            if (string.IsNullOrWhiteSpace(body)) return null;
            try
            {
                return (JsonNode.Parse(body) as JsonObject)?["id"]?.GetValue<string>();
            }
            catch (Exception ex) when (ex is JsonException || ex is InvalidOperationException || ex is FormatException)
            {
                return null;
            }
        }

        /// <summary>Graph's error message from an error body, or the body itself.</summary>
        public static string ErrorMessage(string body)
        {
            if (string.IsNullOrWhiteSpace(body)) return "(no response body)";
            // insufficient_claims: a protected action needs an authentication context. "CDT token is required": Graph
            // allows the call (such as emptying a named location from the recycle bin) only to a signed-in admin.
            if (body.IndexOf("CDT token is required", StringComparison.OrdinalIgnoreCase) >= 0)
            {
                return "Graph allows this change (such as emptying a Conditional Access policy or named location from the recycle bin) " +
                    "only to a signed-in admin, not to an app. Sign in interactively as an admin (Connect-Maester -Restore), or make the change in the Entra admin center.";
            }
            if (body.IndexOf("insufficient_claims", StringComparison.OrdinalIgnoreCase) >= 0)
            {
                return "The tenant protects this change with Conditional Access (a protected action that needs an authentication context). " +
                    "Sign in interactively as an admin who can meet it (Connect-Maester -Restore), or make the change in the Entra admin center.";
            }
            try
            {
                var error = (JsonNode.Parse(body) as JsonObject)?["error"] as JsonObject;
                string code = error?["code"]?.GetValue<string>();
                string message = error?["message"]?.GetValue<string>();
                if (!string.IsNullOrEmpty(message)) return string.IsNullOrEmpty(code) ? message : code + ": " + message;
            }
            catch (Exception ex) when (ex is JsonException || ex is InvalidOperationException || ex is FormatException)
            {
                // Not JSON; the text is returned below.
            }
            return Trim(body);
        }

        private static string Trim(string body)
        {
            if (body == null) return null;
            return body.Length <= 4000 ? body : body.Substring(0, 4000) + "...";
        }
    }
}
