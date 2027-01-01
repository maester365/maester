using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using Maester.Engine.Backup.Restore;

namespace Maester.Engine.Backup.Browser
{
    /// <summary>What the browser asks its host to plan: objects from one backup and the plan's options.</summary>
    public sealed class MtBrowserRestoreRequest
    {
        /// <summary>The backup the objects go back to.</summary>
        public string SnapshotId { get; set; }

        /// <summary>The objects, each whole or with the properties to put back.</summary>
        public MtRestoreTarget[] Targets { get; set; } = Array.Empty<MtRestoreTarget>();

        /// <summary>Recreate deleted objects the restored ones need (New-MtRestorePlan -IncludeDependencies).</summary>
        public bool IncludeDependencies { get; set; }

        /// <summary>Remove members, owners and other related objects added since the backup (New-MtRestorePlan -RemoveAdded).</summary>
        public bool RemoveAdded { get; set; }
    }

    /// <summary>
    /// How the browser restores: Show-MtBackup fills it in with the connection and with functions that call
    /// New-MtRestorePlan and Invoke-MtRestore, so the browser plans and writes the way those commands do; tests fill it in
    /// with their own functions. Without a host, the browser only writes AI prompts.
    /// </summary>
    public sealed class MtBrowserRestoreHost
    {
        /// <summary>The tenant the session is signed in to, or null when it is not signed in.</summary>
        public string ConnectedTenantId { get; set; }

        /// <summary>Who is signed in (an account or an app), to show before writing.</summary>
        public string Account { get; set; }

        /// <summary>The folder of the backup store, as AI prompts name it.</summary>
        public string StorePath { get; set; }

        /// <summary>The types Maester has a restore recipe for.</summary>
        public HashSet<string> RecipeTypes { get; } = new HashSet<string>(StringComparer.Ordinal);

        /// <summary>The catalogue's restore block (JSON) of each type, for AI prompts.</summary>
        public Dictionary<string, string> RestoreHints { get; } = new Dictionary<string, string>(StringComparer.Ordinal);

        /// <summary>Makes and saves a restore plan; reads the tenant, writes nothing to it.</summary>
        public Func<MtBrowserRestoreRequest, MtRestorePlan> Plan { get; set; }

        /// <summary>Runs a saved plan by its ID and returns each step's result.</summary>
        public Func<string, MtRestoreStepResult[]> Run { get; set; }

        /// <summary>Saves an AI prompt and returns the file's path. Defaults to the store's restores/prompts folder.</summary>
        public Func<string, string> SavePrompt { get; set; }
    }

    public sealed partial class MtBackupBrowser
    {
        private enum RestoreStage { None, Properties, Review, Planning, Plan, Confirm, Running, Done, Prompt }

        private readonly List<MtBrowserRestoreItem> _marks = new List<MtBrowserRestoreItem>();
        private RestoreStage _stage;
        private List<MtBrowserRestoreItem> _restoreItems = new List<MtBrowserRestoreItem>();
        private bool _includeDependencies;
        private bool _removeAdded;
        private MtRestorePlan _restorePlan;
        private MtRestoreStepResult[] _restoreResults;
        private string _restoreError;
        private readonly ListState _restoreView = new ListState();
        private int _restoreViewLines;
        private int _restorePage = 10;
        private string _promptText;
        private string _promptFile;
        private RestoreStage _promptReturn;
        private Action _pendingWork;

        // The property picker.
        private MtBrowserRestoreItem _pickItem;
        private List<string> _pickUnits = new List<string>();
        private readonly HashSet<string> _pickChecked = new HashSet<string>(StringComparer.Ordinal);
        private readonly ListState _pickList = new ListState();

        /// <summary>How the browser plans and runs restores; null to only write AI prompts.</summary>
        public MtBrowserRestoreHost RestoreHost { get; set; }

        /// <summary>The objects marked for a restore (Space), all from one backup.</summary>
        public IReadOnlyList<MtBrowserRestoreItem> Marked { get { return _marks; } }

        /// <summary>The objects the open restore dialog is about.</summary>
        public IReadOnlyList<MtBrowserRestoreItem> RestoreItems { get { return _restoreItems; } }

        /// <summary>The plan the restore dialog shows, once made.</summary>
        public MtRestorePlan RestorePlan { get { return _restorePlan; } }

        /// <summary>The results of the last restore run in the dialog.</summary>
        public MtRestoreStepResult[] RestoreResults { get { return _restoreResults; } }

        /// <summary>The last AI prompt written, and the file it was saved to.</summary>
        public string RestorePrompt { get { return _promptText; } }

        /// <summary>The file the last AI prompt was saved to, or null.</summary>
        public string RestorePromptFile { get { return _promptFile; } }

        /// <summary>The properties the picker offers, and the ones ticked.</summary>
        public List<string> PickerProperties { get { return _pickUnits; } }

        /// <summary>Whether a restore dialog or the property picker is open.</summary>
        public bool RestoreOpen { get { return _stage != RestoreStage.None; } }

        /// <summary>
        /// True when a key press left slow work to do (planning or a restore), which <see cref="Run"/> does after drawing
        /// the frame that says it is under way.
        /// </summary>
        public bool HasPendingWork { get { return _pendingWork != null; } }

        /// <summary>Does the slow work a key press left (<see cref="HasPendingWork"/>).</summary>
        public void DoPendingWork()
        {
            var work = _pendingWork;
            _pendingWork = null;
            work?.Invoke();
        }

        #region Choosing what to restore

        private MtBrowserRestoreItem ItemFromObject(MtBrowserObjectRow obj)
        {
            if (obj == null || CurrentSnapshot == null) return null;
            return new MtBrowserRestoreItem { Type = obj.Type ?? (SelectedType == null ? null : SelectedType.Type), Key = obj.Key, Name = obj.Name, SnapshotId = CurrentSnapshot.SnapshotId, Sha256 = obj.Sha256 };
        }

        private MtBrowserRestoreItem ItemFromChange(MtBackupChange change)
        {
            if (change == null || change.Change == MtBackupChangeKind.NotCompared || _from < 0 || _to < 0) return null;
            var item = new MtBrowserRestoreItem
            {
                Type = change.Type, Key = change.Key, Name = change.Name,
                SnapshotId = _model.Snapshots[_from].SnapshotId, Sha256 = change.FromSha256,
                LaterSnapshotId = _model.Snapshots[_to].SnapshotId, LaterSha256 = change.ToSha256,
            };
            // Added after the From backup: going back to it means removing the object.
            if (change.Change == MtBackupChangeKind.Added) item.Remove = true;
            return item;
        }

        private MtBrowserRestoreItem ItemFromVersion()
        {
            int i = _versionList.Selected;
            if (_historyObject == null || i < 0 || i >= _versions.Count) return null;
            var v = _versions[i];
            var latest = _versions[_versions.Count - 1];
            var item = new MtBrowserRestoreItem
            {
                Type = _historyObject.Type, Key = _historyObject.Key, Name = _historyObject.Name,
                SnapshotId = v.LastSnapshotId, Sha256 = v.Sha256,
            };
            if (!ReferenceEquals(v, latest)) { item.LaterSnapshotId = latest.LastSnapshotId; item.LaterSha256 = latest.Sha256; }
            return item;
        }

        /// <summary>The object the current screen points at, as something to restore, or null.</summary>
        private MtBrowserRestoreItem CurrentItem()
        {
            switch (Tab)
            {
                case MtBrowserTab.Browse: return _focus >= 1 ? ItemFromObject(SelectedObject) : null;
                case MtBrowserTab.Compare: return ItemFromChange(SelectedChange);
                case MtBrowserTab.History: return ItemFromVersion();
                default: return null;
            }
        }

        private MtBrowserRestoreItem MarkOf(MtBrowserRestoreItem item)
        {
            return item == null ? null : _marks.Find(m => m.Id == item.Id && m.SnapshotId == item.SnapshotId);
        }

        /// <summary>Whether an object of the backup Browse shows is marked.</summary>
        private bool IsMarked(string type, string key, string snapshotId)
        {
            foreach (var m in _marks) if (m.Type == type && string.Equals(m.Key, key, StringComparison.OrdinalIgnoreCase) && m.SnapshotId == snapshotId) return true;
            return false;
        }

        /// <summary>Marks or unmarks an object. A restore uses one backup, so marking one from another backup starts again.</summary>
        private void ToggleMark(MtBrowserRestoreItem item)
        {
            if (item == null) { _message = Tab == MtBrowserTab.Browse ? "Choose an object to mark (\u2192 moves to the objects)." : "Nothing to mark here."; return; }
            var had = MarkOf(item);
            if (had != null) { _marks.Remove(had); _message = MarkedMessage("Unmarked " + item.Label); return; }
            Mark(item);
        }

        private void Mark(MtBrowserRestoreItem item)
        {
            bool restarted = false;
            if (_marks.Count > 0 && _marks[0].SnapshotId != item.SnapshotId) { _marks.Clear(); restarted = true; }
            var had = MarkOf(item);
            if (had != null) _marks.Remove(had);
            _marks.Add(item);
            _message = MarkedMessage((restarted ? "Started a new selection (a restore uses one backup): marked " : "Marked ") + item.Label +
                (item.Properties.Length > 0 ? " (" + item.Properties.Length + (item.Properties.Length == 1 ? " property)" : " properties)") : string.Empty));
        }

        private string MarkedMessage(string text)
        {
            return text + "  \u00b7  " + _marks.Count + " marked, r restores";
        }

        /// <summary>Opens the restore dialog for the marked objects, or the one the screen points at.</summary>
        private void OpenRestore()
        {
            var items = new List<MtBrowserRestoreItem>(_marks);
            if (items.Count == 0)
            {
                var item = CurrentItem();
                if (item == null) { _message = Tab == MtBrowserTab.Browse ? "Choose an object to restore (\u2192 moves to the objects)." : "Choose an object to restore."; return; }
                items.Add(item);
            }
            _restoreItems = items;
            _restorePlan = null;
            _restoreResults = null;
            _restoreError = null;
            _restoreView.Reset();
            _stage = RestoreStage.Review;
        }

        /// <summary>Opens the property picker for the object the screen points at.</summary>
        private void OpenPropertyPicker()
        {
            var item = CurrentItem();
            if (item == null) { _message = Tab == MtBrowserTab.Browse ? "Choose an object first (\u2192 moves to the objects)." : "Choose an object first."; return; }
            if (item.Remove) { _message = "It was added after the backup, so it has no properties to put back."; return; }
            var units = PropertiesToOffer(item);
            if (units.Count == 0) { _message = "This object has no properties to choose from; r restores it whole."; return; }
            _pickItem = item;
            _pickUnits = units;
            _pickChecked.Clear();
            var mark = MarkOf(item);
            // Tick what the mark already holds, where the picker offers it (Compare offers only what changed).
            if (mark != null) foreach (string p in mark.Properties) if (units.Contains(p)) _pickChecked.Add(p);
            _pickList.Reset();
            _stage = RestoreStage.Properties;
        }

        /// <summary>
        /// The properties to offer for an object: in Compare, the ones that changed; in History, the ones that differ from
        /// the latest version; otherwise, and when nothing differs, the object's top-level properties. Volatile ones are
        /// left out.
        /// </summary>
        private List<string> PropertiesToOffer(MtBrowserRestoreItem item)
        {
            var info = _model.GetObjectInfo(item.Sha256);
            var vol = info == null ? new List<string>() : info.Volatile;
            var units = new List<string>();
            IEnumerable<string> paths = null;
            if (Tab == MtBrowserTab.Compare)
            {
                var change = SelectedChange;
                if (change != null && change.Change == MtBackupChangeKind.Changed) paths = change.Paths;
            }
            else if (Tab == MtBrowserTab.History && item.LaterSha256 != null)
            {
                try { paths = MtBackupDiff.ChangedPaths(_model.ReadEnvelope(item.Sha256), _model.ReadEnvelope(item.LaterSha256)); }
                catch (Exception ex) when (ex is JsonException || ex is System.IO.IOException || ex is ArgumentException) { paths = null; }
            }
            if (paths != null)
            {
                foreach (string p in paths)
                {
                    string unit = MtRestoreCompare.PropertyOf(p);
                    if (string.IsNullOrEmpty(unit) || units.Contains(unit) || IsVolatile(unit, vol)) continue;
                    units.Add(unit);
                }
            }
            if (units.Count == 0)
            {
                foreach (string name in TopLevelNames(item.Sha256))
                {
                    if (name == "id" || name.StartsWith("@odata.", StringComparison.Ordinal) || IsVolatile(name, vol)) continue;
                    string unit = MtRestoreCompare.JoinPath(new[] { name });
                    if (!units.Contains(unit)) units.Add(unit);
                }
            }
            return units;
        }

        private static bool IsVolatile(string unit, List<string> vol)
        {
            var parts = MtRestoreCompare.SplitPath(unit);
            foreach (string v in vol)
            {
                var vp = v.Split('.');
                if (vp.Length > parts.Length) continue;
                bool inside = true;
                for (int i = 0; i < vp.Length; i++) if (!string.Equals(vp[i], parts[i], StringComparison.Ordinal)) { inside = false; break; }
                if (inside) return true;
            }
            return false;
        }

        private List<string> TopLevelNames(string sha256)
        {
            var names = new List<string>();
            try
            {
                var envelope = JsonNode.Parse(_model.ReadEnvelope(sha256) ?? "null") as JsonObject;
                var obj = envelope != null && envelope.TryGetPropertyValue("object", out JsonNode o) ? o as JsonObject : envelope;
                if (obj != null) foreach (var p in obj) names.Add(p.Key);
            }
            catch (Exception ex) when (ex is JsonException || ex is System.IO.IOException || ex is ArgumentException)
            {
                // An object that can't be read offers nothing.
            }
            return names;
        }

        #endregion

        #region Restore dialog input

        private void HandleRestore(MtInput input)
        {
            switch (_stage)
            {
                case RestoreStage.Properties: HandlePropertyPicker(input); return;
                case RestoreStage.Planning:
                case RestoreStage.Running:
                    return; // Busy: the work runs before the next key is read.
                case RestoreStage.Prompt:
                    if (input.Key == ConsoleKey.Escape || input.Char == 'q' || input.Key == ConsoleKey.Enter) { _stage = _promptReturn; _restoreView.Reset(); return; }
                    if (input.Char == 'y') { PendingCopy = _promptText; _message = "Copied the prompt"; return; }
                    _restoreView.Scroll(input, _restoreViewLines, _restorePage);
                    return;
                case RestoreStage.Confirm:
                    if (input.Char == 'y' || input.Char == 'Y') { StartRun(); return; }
                    _stage = RestoreStage.Plan;
                    _message = "Nothing was written.";
                    return;
                default: break;
            }
            if (input.Key == ConsoleKey.Escape || input.Char == 'q')
            {
                _stage = RestoreStage.None;
                if (_restoreResults == null) _message = "Nothing was written." + (_marks.Count > 0 ? "  " + _marks.Count + " still marked." : string.Empty);
                return;
            }
            if (input.Char == 'a') { WritePrompt(); return; }
            switch (_stage)
            {
                case RestoreStage.Review:
                    if (input.Char == 'd') { _includeDependencies = !_includeDependencies; return; }
                    if (input.Char == 'm') { _removeAdded = !_removeAdded; return; }
                    if (input.Char == 'c') { _marks.Clear(); _stage = RestoreStage.None; _message = "Cleared the marks."; return; }
                    if (input.Key == ConsoleKey.Enter) { StartPlan(); return; }
                    break;
                case RestoreStage.Plan:
                    if (input.Key == ConsoleKey.Enter)
                    {
                        if (_restorePlan == null || WriteCount(_restorePlan) == 0) { _message = "The plan writes nothing."; return; }
                        _stage = RestoreStage.Confirm;
                        return;
                    }
                    if (input.Key == ConsoleKey.Backspace) { _stage = RestoreStage.Review; _restoreView.Reset(); return; }
                    break;
                default: break;
            }
            _restoreView.Scroll(input, _restoreViewLines, _restorePage);
        }

        private void HandlePropertyPicker(MtInput input)
        {
            if (input.Key == ConsoleKey.Escape || input.Char == 'q') { _stage = RestoreStage.None; _pickItem = null; return; }
            if (input.Key == ConsoleKey.Spacebar || input.Char == ' ' || input.Char == 'x')
            {
                if (_pickList.Valid(_pickUnits.Count))
                {
                    string unit = _pickUnits[_pickList.Selected];
                    if (!_pickChecked.Remove(unit)) _pickChecked.Add(unit);
                }
                return;
            }
            if (input.Char == 'a')
            {
                bool all = _pickChecked.Count < _pickUnits.Count;
                _pickChecked.Clear();
                if (all) foreach (string u in _pickUnits) _pickChecked.Add(u);
                return;
            }
            if (input.Key == ConsoleKey.Enter || input.Char == 'r')
            {
                var item = _pickItem;
                _pickItem = null;
                _stage = RestoreStage.None;
                var chosen = _pickUnits.Where(u => _pickChecked.Contains(u)).ToArray();
                if (chosen.Length == 0)
                {
                    // No properties would mean the whole object: never turn an empty choice into that.
                    _message = "No property ticked; the marks are as they were.";
                    return;
                }
                item.Properties = chosen;
                Mark(item);
                if (input.Char == 'r') OpenRestore();
                return;
            }
            _pickList.Navigate(input, _pickUnits.Count, _restorePage);
        }

        private string NotReady()
        {
            var host = RestoreHost;
            if (host == null || host.Plan == null || host.Run == null) return "Restoring needs Show-MtBackup; this browser can only write AI prompts.";
            if (string.IsNullOrEmpty(host.ConnectedTenantId))
                return "Not signed in. To restore, quit (q), run Connect-Maester -Restore, then Show-MtBackup again.";
            if (!string.Equals(host.ConnectedTenantId, _model.TenantId, StringComparison.OrdinalIgnoreCase))
                return "Signed in to tenant " + host.ConnectedTenantId + ", not this backup's tenant " + _model.TenantId + ". Restoring into another tenant is not supported yet.";
            return null;
        }

        private bool CanRestore(MtBrowserRestoreItem item)
        {
            return !item.Remove && RestoreHost != null && RestoreHost.RecipeTypes.Contains(item.Type ?? string.Empty);
        }

        private void StartPlan()
        {
            string notReady = NotReady();
            if (notReady != null) { _message = notReady; return; }
            var targets = _restoreItems.Where(CanRestore).Select(i => new MtRestoreTarget(i.Type, i.Key, i.Properties)).ToArray();
            if (targets.Length == 0) { _message = "Maester has no restore recipe for these; press a for an AI prompt."; return; }
            var request = new MtBrowserRestoreRequest
            {
                SnapshotId = _restoreItems[0].SnapshotId, Targets = targets,
                IncludeDependencies = _includeDependencies, RemoveAdded = _removeAdded,
            };
            _stage = RestoreStage.Planning;
            _restoreError = null;
            _pendingWork = () =>
            {
                try
                {
                    _restorePlan = RestoreHost.Plan(request);
                    if (_restorePlan == null) _restoreError = "The plan could not be made.";
                }
                catch (Exception ex)
                {
                    _restorePlan = null;
                    _restoreError = "The plan could not be made: " + ErrorText(ex);
                }
                _restoreView.Reset();
                _stage = RestoreStage.Plan;
            };
        }

        private void StartRun()
        {
            var plan = _restorePlan;
            if (plan == null) { _stage = RestoreStage.Plan; return; }
            _stage = RestoreStage.Running;
            _pendingWork = () =>
            {
                try
                {
                    _restoreResults = RestoreHost.Run(plan.PlanId) ?? Array.Empty<MtRestoreStepResult>();
                    _restoreError = null;
                }
                catch (Exception ex)
                {
                    _restoreResults = Array.Empty<MtRestoreStepResult>();
                    _restoreError = "The restore stopped: " + ErrorText(ex);
                }
                // What was put back is no longer marked; an object with a step that failed, was blocked or did not run
                // keeps its mark for another try.
                if (_restoreError == null) foreach (var i in _restoreItems) { var m = MarkOf(i); if (m != null && CanRestore(m) && Restored(i)) _marks.Remove(m); }
                _restoreView.Reset();
                _stage = RestoreStage.Done;
            };
        }

        private static string ErrorText(Exception ex)
        {
            var e = ex;
            while (e.InnerException != null && (e is System.Reflection.TargetInvocationException || e.Message.Length == 0)) e = e.InnerException;
            string text = e.Message ?? e.GetType().Name;
            // A PowerShell error thrown inside the host's function arrives wrapped: keep its own message.
            const string marker = "Exception calling \"Invoke\"";
            if (text.StartsWith(marker, StringComparison.Ordinal) && e.InnerException != null) text = e.InnerException.Message;
            return text.Replace('\n', ' ').Replace('\r', ' ');
        }

        private static bool Succeeded(string status)
        {
            return status == "verified" || status == "done" || status == "noChange";
        }

        // The plan's steps for an object: its own step and the steps for its related objects (members, owners).
        private List<MtRestoreStep> StepsFor(MtBrowserRestoreItem item)
        {
            if (_restorePlan == null) return new List<MtRestoreStep>();
            return _restorePlan.Steps.FindAll(s => s.Type == item.Type && string.Equals(s.Key, item.Key, StringComparison.OrdinalIgnoreCase));
        }

        private MtRestoreStepResult ResultOf(MtRestoreStep step)
        {
            return _restoreResults == null ? null : Array.Find(_restoreResults, r => r.StepId == step.Id);
        }

        // True when every step for the object ran and the object now matches the backup (or already did).
        private bool Restored(MtBrowserRestoreItem item)
        {
            var steps = StepsFor(item);
            return steps.Count > 0 && steps.TrueForAll(s => { var r = ResultOf(s); return r != null && Succeeded(r.Status); });
        }

        private static int WriteCount(MtRestorePlan plan)
        {
            return plan == null ? 0 : plan.Steps.Count(s => s.Writes);
        }

        /// <summary>The objects an AI prompt is for: those Maester cannot restore, or all of them when it can restore every one.</summary>
        private List<MtBrowserRestoreItem> PromptItems()
        {
            var items = new List<MtBrowserRestoreItem>();
            foreach (var i in _restoreItems)
            {
                var copy = new MtBrowserRestoreItem
                {
                    Type = i.Type, Key = i.Key, Name = i.Name, SnapshotId = i.SnapshotId, Sha256 = i.Sha256, Properties = i.Properties,
                    Remove = i.Remove, LaterSnapshotId = i.LaterSnapshotId, LaterSha256 = i.LaterSha256,
                };
                // Every step for the object counts: a description put back is not enough when its members step failed.
                var steps = StepsFor(i);
                var blocked = steps.Find(s => s.Action == MtRestoreAction.Blocked);
                var bad = steps.Select(ResultOf).FirstOrDefault(r => r != null && !Succeeded(r.Status));
                if (blocked != null) copy.Reason = blocked.Reason;
                else if (bad != null) copy.Reason = "The restore " + bad.Status + " (" + bad.StepId + "): " + bad.Message;
                else if (!i.Remove && !CanRestore(i)) copy.Reason = "There is no restore recipe for " + i.Type + " in this version of Maester.";
                if (copy.Remove || copy.Reason != null) items.Add(copy);
            }
            if (items.Count > 0) return items;
            return _restoreItems.Select(i => new MtBrowserRestoreItem
            {
                Type = i.Type, Key = i.Key, Name = i.Name, SnapshotId = i.SnapshotId, Sha256 = i.Sha256, Properties = i.Properties,
                Remove = i.Remove, LaterSnapshotId = i.LaterSnapshotId, LaterSha256 = i.LaterSha256,
            }).ToList();
        }

        private void WritePrompt()
        {
            var host = RestoreHost;
            var items = PromptItems();
            string storePath = host != null && !string.IsNullOrEmpty(host.StorePath) ? host.StorePath : _model.Store.Root;
            _promptText = MtRestorePrompt.Build(_model, storePath, _model.TenantName, items, host == null ? null : host.RestoreHints);
            try
            {
                _promptFile = host != null && host.SavePrompt != null ? host.SavePrompt(_promptText) : MtRestorePrompt.Save(_model.Store, _promptText);
            }
            catch (Exception ex) when (ex is System.IO.IOException || ex is UnauthorizedAccessException)
            {
                _promptFile = null;
            }
            PendingCopy = _promptText;
            _promptReturn = _stage == RestoreStage.Prompt ? RestoreStage.Review : _stage;
            _restoreView.Reset();
            _stage = RestoreStage.Prompt;
        }

        #endregion

        #region Restore dialog rendering

        private sealed class DialogLine
        {
            public DialogLine(string text, MtStyle style, int indent = 0) { Text = text; Style = style; Indent = indent; }
            public string Text;
            public MtStyle Style;
            public int Indent;
        }

        private void RenderRestore(MtScreenBuffer f)
        {
            if (_stage == RestoreStage.Properties) { RenderPropertyPicker(f); return; }
            var lines = new List<DialogLine>();
            string title, footer;
            var host = RestoreHost;
            string snapshotTime = SnapshotTime(_restoreItems.Count > 0 ? _restoreItems[0].SnapshotId : null);
            string tenant = string.IsNullOrEmpty(_model.TenantName) ? _model.TenantId : _model.TenantName + "  " + _model.TenantId;
            switch (_stage)
            {
                case RestoreStage.Review:
                    title = "Restore to the backup of " + snapshotTime;
                    lines.Add(new DialogLine("Tenant  " + tenant, MtStyle.Normal));
                    string notReady = NotReady();
                    lines.Add(notReady == null
                        ? new DialogLine("Signed in as " + (string.IsNullOrEmpty(host.Account) ? "(unknown)" : host.Account) + ". Planning reads the tenant and changes nothing.", MtStyle.Dim)
                        : new DialogLine(notReady, MtStyle.Gap));
                    lines.Add(new DialogLine(string.Empty, MtStyle.Normal));
                    lines.Add(new DialogLine(_restoreItems.Count == 1 ? "This goes back to how it was in the backup:" : "These go back to how they were in the backup:", MtStyle.Title));
                    foreach (var item in _restoreItems) AddItemLines(lines, item);
                    lines.Add(new DialogLine(string.Empty, MtStyle.Normal));
                    lines.Add(new DialogLine("[d] Recreate deleted objects they need (new ids): " + (_includeDependencies ? "on" : "off"), _includeDependencies ? MtStyle.Accent : MtStyle.Normal));
                    lines.Add(new DialogLine("[m] Remove members, owners and other related objects added since the backup: " + (_removeAdded ? "on" : "off"), _removeAdded ? MtStyle.Accent : MtStyle.Normal));
                    footer = (notReady == null && _restoreItems.Any(CanRestore) ? "Enter plan  " : string.Empty) + "a AI prompt  d m options  c clear marks  Esc cancel";
                    break;
                case RestoreStage.Planning:
                    title = "Planning";
                    lines.Add(new DialogLine("Reading the tenant to see what differs from the backup of " + snapshotTime + "\u2026", MtStyle.Normal));
                    lines.Add(new DialogLine("Nothing is written while planning.", MtStyle.Dim));
                    footer = "Please wait";
                    break;
                case RestoreStage.Plan:
                case RestoreStage.Confirm:
                    title = _restorePlan == null ? "Restore plan" : "Restore plan " + _restorePlan.PlanId;
                    if (_restoreError != null) lines.Add(new DialogLine(_restoreError, MtStyle.Removed));
                    if (_restorePlan != null) AddPlanLines(lines, _restorePlan);
                    int writes = WriteCount(_restorePlan);
                    footer = _stage == RestoreStage.Confirm
                        ? "Write " + Plural(writes, "change") + " to " + (string.IsNullOrEmpty(_model.TenantName) ? _model.TenantId : _model.TenantName) + "?  y restore  any other key cancel"
                        : (writes > 0 ? "Enter restore " + Plural(writes, "change") + "  " : "Nothing to write  ") + "a AI prompt  Backspace back  Esc close";
                    break;
                case RestoreStage.Running:
                    title = "Restoring";
                    lines.Add(new DialogLine("Writing " + Plural(WriteCount(_restorePlan), "change") + " to the tenant\u2026", MtStyle.Normal));
                    lines.Add(new DialogLine("Each object is read back until it matches the backup, which can take up to a minute.", MtStyle.Dim));
                    footer = "Please wait";
                    break;
                case RestoreStage.Done:
                    title = "Restore " + (_restorePlan == null ? string.Empty : _restorePlan.PlanId);
                    AddResultLines(lines);
                    footer = "a AI prompt  Esc close";
                    break;
                case RestoreStage.Prompt:
                    title = "AI prompt";
                    lines.Add(new DialogLine("Paste this into your AI coding agent. It was copied to the clipboard, if your terminal allows it (y copies again).", MtStyle.Title));
                    if (_promptFile != null) lines.Add(new DialogLine("Saved to " + _promptFile, MtStyle.Dim));
                    lines.Add(new DialogLine(string.Empty, MtStyle.Normal));
                    foreach (string l in (_promptText ?? string.Empty).Replace("\r", string.Empty).Split('\n')) lines.Add(new DialogLine(l, MtStyle.Normal));
                    footer = "\u2191\u2193 scroll  y copy  Esc back";
                    break;
                default:
                    return;
            }
            DrawDialog(f, title, lines, footer);
        }

        private string SnapshotTime(string snapshotId)
        {
            foreach (var s in _model.Snapshots)
                if (s.SnapshotId == snapshotId) return MtBackupBrowserModel.FormatTime(s.Timestamp) + " " + MtBackupBrowserModel.FormatOffset(s.Timestamp);
            return snapshotId ?? string.Empty;
        }

        private void AddItemLines(List<DialogLine> lines, MtBrowserRestoreItem item)
        {
            string how = item.Remove ? "added since the backup: AI prompt only (Maester's restore does not remove one object)"
                : CanRestore(item) ? "Maester restores it"
                : RestoreHost == null ? "AI prompt"
                : "no restore recipe yet: AI prompt";
            lines.Add(new DialogLine("\u2022 " + ShortType(item.Type) + "  " + item.Label, CanRestore(item) ? MtStyle.Normal : MtStyle.Gap, 1));
            string what = item.Remove ? "Remove it" : item.Properties.Length == 0 ? "Whole object" : "Only " + string.Join(", ", item.Properties);
            lines.Add(new DialogLine(what + "  \u00b7  " + how, MtStyle.Dim, 3));
        }

        private void AddPlanLines(List<DialogLine> lines, MtRestorePlan plan)
        {
            int writes = WriteCount(plan), blocked = plan.Steps.Count(s => s.Action == MtRestoreAction.Blocked);
            lines.Add(new DialogLine(Plural(writes, "step") + " write to the tenant" + (blocked > 0 ? ", " + blocked + " blocked" : string.Empty) + ". Review them before you restore.", MtStyle.Title));
            if (plan.Permissions != null && plan.Permissions.Length > 0 && writes > 0) lines.Add(new DialogLine("Needs " + string.Join(", ", plan.Permissions), MtStyle.Dim));
            foreach (var s in plan.Steps)
            {
                lines.Add(new DialogLine(string.Empty, MtStyle.Normal));
                MtStyle style = s.Action == MtRestoreAction.Blocked ? MtStyle.Gap : s.Action == MtRestoreAction.NoChange ? MtStyle.Dim
                    : s.Action == MtRestoreAction.Remove ? MtStyle.Removed : MtStyle.Accent;
                lines.Add(new DialogLine(s.Id + "  " + s.Action + "  " + ShortType(s.Type) + "  " + (string.IsNullOrEmpty(s.Name) ? s.Key : s.Name) + (s.Requested ? string.Empty : "  (needed by another step)"), style, 1));
                if (!string.IsNullOrEmpty(s.Reason)) lines.Add(new DialogLine(s.Reason, MtStyle.Normal, 3));
                if (s.Writes && s.Properties != null && s.Properties.Length > 0) lines.Add(new DialogLine("Changes " + string.Join(", ", s.Properties), MtStyle.Dim, 3));
                foreach (string w in s.Warnings ?? Array.Empty<string>()) lines.Add(new DialogLine("\u26a0 " + w, MtStyle.Gap, 3));
            }
            var notPlanned = _restoreItems.Where(i => !CanRestore(i)).ToList();
            if (notPlanned.Count > 0)
            {
                lines.Add(new DialogLine(string.Empty, MtStyle.Normal));
                lines.Add(new DialogLine("Not in the plan (a writes an AI prompt for them):", MtStyle.Gap));
                foreach (var i in notPlanned) AddItemLines(lines, i);
            }
        }

        private void AddResultLines(List<DialogLine> lines)
        {
            if (_restoreError != null) lines.Add(new DialogLine(_restoreError, MtStyle.Removed));
            var results = _restoreResults ?? Array.Empty<MtRestoreStepResult>();
            bool failed = _restoreError != null, incomplete = false;
            foreach (var r in results)
            {
                bool ok = Succeeded(r.Status);
                bool bad = !ok && r.Status != "skipped";
                failed |= bad;
                incomplete |= r.Status == "skipped";
                lines.Add(new DialogLine((ok ? "\u2713 " : bad ? "\u2717 " : "\u00b7 ") + r.StepId + "  " + r.Status + "  " + ShortType(r.Type) + "  " + r.Name, ok ? MtStyle.Added : bad ? MtStyle.Removed : MtStyle.Dim, 1));
                if (!string.IsNullOrEmpty(r.Message)) lines.Add(new DialogLine(r.Message, MtStyle.Normal, 3));
                foreach (string w in r.Warnings ?? Array.Empty<string>()) lines.Add(new DialogLine("\u26a0 " + w, MtStyle.Gap, 3));
            }
            lines.Add(new DialogLine(string.Empty, MtStyle.Normal));
            if (_restorePlan != null)
            {
                lines.Add(failed
                    ? new DialogLine("Fix the cause, then run Invoke-MtRestore -PlanId " + _restorePlan.PlanId + " to continue where it stopped; Export-MtRestoreDiagnostic -PlanId " + _restorePlan.PlanId + " collects what is needed to fix it.", MtStyle.Gap)
                    : incomplete
                        ? new DialogLine("Not finished: some steps were blocked or did not run, and their objects stay marked. a writes an AI prompt for them; Get-MtRestore -PlanId " + _restorePlan.PlanId + " shows the journal.", MtStyle.Gap)
                        : new DialogLine("Done. Get-MtRestore -PlanId " + _restorePlan.PlanId + " shows the journal. The next backup records the restored objects.", MtStyle.Dim));
            }
        }

        private void RenderPropertyPicker(MtScreenBuffer f)
        {
            int w = Math.Min(f.Width - 4, 72), h = Math.Max(7, Math.Min(f.Height - 4, _pickUnits.Count + 6));
            int x = (f.Width - w) / 2, y = (f.Height - h) / 2;
            _hits.Clear();
            f.Fill(x, y, w, h, MtStyle.Normal);
            DrawFrame(f, x, y, w, h, Trim("Properties to put back \u00b7 " + (_pickItem == null ? string.Empty : _pickItem.Label), w - 8), true);
            int listH = h - 5, innerW = w - 4;
            _restorePage = Math.Max(1, listH);
            _pickList.Clamp(_pickUnits.Count, listH);
            for (int r = 0; r < listH && _pickList.Top + r < _pickUnits.Count; r++)
            {
                int i = _pickList.Top + r;
                string unit = _pickUnits[i];
                bool on = _pickChecked.Contains(unit);
                MtStyle style = i == _pickList.Selected ? MtStyle.Selected : MtStyle.Normal;
                if (style != MtStyle.Normal) f.Fill(x + 1, y + 1 + r, w - 2, 1, style);
                f.Put(x + 2, y + 1 + r, on ? "[\u2713] " : "[ ] ", style == MtStyle.Normal ? (on ? MtStyle.Accent : MtStyle.Dim) : style);
                f.Put(x + 6, y + 1 + r, unit, style, innerW - 4);
            }
            ScrollThumb(f, x + w - 1, y, listH, _pickList.Top, _pickUnits.Count, true);
            f.Put(x + 2, y + h - 3, _pickChecked.Count + " of " + _pickUnits.Count + " ticked. A list is put back whole.", MtStyle.Dim, innerW);
            f.Put(x + 2, y + h - 2, "Space tick  a all  Enter mark  r restore now  Esc cancel", MtStyle.Accent, innerW);
            _hits.Add(new HitArea(x + 1, y + 1, w - 2, listH, row =>
            {
                if (_pickList.Top + row >= _pickUnits.Count) return;
                _pickList.Select(_pickList.Top + row, _pickUnits.Count);
                string unit = _pickUnits[_pickList.Selected];
                if (!_pickChecked.Remove(unit)) _pickChecked.Add(unit);
            }, input => _pickList.Navigate(input, _pickUnits.Count, listH)));
        }

        private void DrawDialog(MtScreenBuffer f, string title, List<DialogLine> lines, string footer)
        {
            int w = Math.Min(f.Width - 2, Math.Max(60, f.Width * 4 / 5)), h = Math.Max(6, f.Height - 4);
            int x = (f.Width - w) / 2, y = (f.Height - h) / 2;
            _hits.Clear();
            f.Fill(x, y, w, h, MtStyle.Normal);
            DrawFrame(f, x, y, w, h, Trim(title, w - 8), true);
            int innerW = w - 4, innerH = h - 4;
            // Long lines wrap at the dialog's width, under their indent.
            var rows = new List<DialogLine>();
            foreach (var l in lines)
            {
                int width = Math.Max(10, innerW - l.Indent);
                foreach (string part in Wrap(l.Text, width)) rows.Add(new DialogLine(part, l.Style, l.Indent));
            }
            _restoreViewLines = rows.Count;
            _restorePage = Math.Max(1, innerH);
            int max = Math.Max(0, rows.Count - innerH);
            if (_restoreView.Top > max) _restoreView.Top = max;
            for (int r = 0; r < innerH && _restoreView.Top + r < rows.Count; r++)
            {
                var l = rows[_restoreView.Top + r];
                f.Put(x + 2 + l.Indent, y + 1 + r, l.Text, l.Style, innerW - l.Indent);
            }
            ScrollThumb(f, x + w - 1, y, h - 2, _restoreView.Top, rows.Count, true);
            f.Put(x + 2, y + h - 2, footer, _stage == RestoreStage.Confirm ? MtStyle.TitleActive : MtStyle.Accent, innerW);
            _hits.Add(new HitArea(x + 1, y + 1, w - 2, innerH, null, input => _restoreView.Scroll(input, _restoreViewLines, _restorePage)));
        }

        private static IEnumerable<string> Wrap(string text, int width)
        {
            if (string.IsNullOrEmpty(text)) { yield return string.Empty; yield break; }
            int start = 0;
            while (start < text.Length)
            {
                int len = Math.Min(width, text.Length - start);
                if (start + len < text.Length)
                {
                    int space = text.LastIndexOf(' ', start + len, len);
                    if (space > start) len = space - start;
                }
                yield return text.Substring(start, len).TrimEnd();
                start += len;
                while (start < text.Length && text[start] == ' ') start++;
            }
        }

        #endregion
    }
}
