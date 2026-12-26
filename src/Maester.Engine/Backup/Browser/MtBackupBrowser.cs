using System;
using System.Collections.Generic;
using System.Threading;

namespace Maester.Engine.Backup.Browser
{
    /// <summary>The browser's screens.</summary>
    public enum MtBrowserTab { Browse, Compare, History }

    /// <summary>
    /// The full-screen backup browser behind Show-MtBackup: Browse (types, objects, an object's JSON), Compare (the
    /// changes between two backups and each change's diff) and History (an object's versions, each diffed with the one
    /// before, and line blame). <see cref="Handle"/> and <see cref="Render"/> know nothing of the console, so tests feed
    /// keys and read frames; <see cref="Run"/> wires them to the real terminal.
    /// </summary>
    public sealed class MtBackupBrowser
    {
        private readonly MtBackupBrowserModel _model;
        private readonly List<HitArea> _hits = new List<HitArea>();

        // Browse.
        private int _snapshot;
        private bool _showSkipped;
        private bool _showVolatile;
        private int _focus; // 0 types, 1 objects, 2 content
        private readonly ListState _types = new ListState();
        private readonly ListState _objects = new ListState();
        private readonly ListState _json = new ListState();
        private string _typeFilter = string.Empty;
        private string _objectFilter = string.Empty;
        private List<MtBrowserTypeRow> _typeRows = new List<MtBrowserTypeRow>();
        private List<MtBrowserObjectRow> _objectRows = new List<MtBrowserObjectRow>();
        private List<MtBrowserJsonLine> _jsonLines = new List<MtBrowserJsonLine>();
        private bool _filtering;

        // Compare.
        private int _from = -1, _to = -1;
        private MtBackupChange[] _changes;
        private readonly ListState _changeList = new ListState();
        private readonly ListState _diffView = new ListState();
        private List<MtBrowserDiffLine> _diffLines = new List<MtBrowserDiffLine>();
        private bool _sideBySide;
        private int _compareFocus;

        // History.
        private MtBrowserObjectRow _historyObject;
        private List<MtBrowserVersion> _versions = new List<MtBrowserVersion>();
        private readonly ListState _versionList = new ListState();
        private readonly ListState _historyView = new ListState();
        private List<MtBrowserDiffLine> _historyDiff = new List<MtBrowserDiffLine>();
        private List<MtBrowserBlameLine> _blame;
        private bool _blameMode;
        private int _historyFocus;

        // Overlays.
        private PickerPurpose _picker = PickerPurpose.None;
        private readonly ListState _pickerList = new ListState();
        private bool _help;
        private string _message;

        public MtBackupBrowser(MtBackupBrowserModel model)
        {
            if (model == null) throw new ArgumentNullException(nameof(model));
            _model = model;
            if (model.Snapshots.Length > 0) LoadSnapshot(0);
        }

        public MtBrowserTab Tab { get; private set; }

        /// <summary>Text to put on the clipboard, set by the copy key; <see cref="Run"/> sends it to the terminal.</summary>
        public string PendingCopy { get; set; }

        /// <summary>The backup Browse shows.</summary>
        public MtBackupSnapshotInfo CurrentSnapshot { get { return _model.Snapshots.Length > 0 ? _model.Snapshots[_snapshot] : null; } }

        /// <summary>The selected type in Browse, or null.</summary>
        public MtBrowserTypeRow SelectedType { get { return _types.Valid(_typeRows.Count) ? _typeRows[_types.Selected] : null; } }

        /// <summary>The selected object in Browse, or null.</summary>
        public MtBrowserObjectRow SelectedObject { get { return _objects.Valid(_objectRows.Count) ? _objectRows[_objects.Selected] : null; } }

        /// <summary>The changes Compare shows, or null before a comparison.</summary>
        public MtBackupChange[] Changes { get { return _changes; } }

        /// <summary>The versions History shows.</summary>
        public List<MtBrowserVersion> Versions { get { return _versions; } }

        /// <summary>Opens the browser on the console and returns when the user quits.</summary>
        public static void Run(MtBackupStore store, string tenantId)
        {
            var model = new MtBackupBrowserModel(store, tenantId);
            if (model.Snapshots.Length == 0) throw new InvalidOperationException("The store holds no backups" + (string.IsNullOrEmpty(tenantId) ? "." : " of tenant " + tenantId + "."));
            var browser = new MtBackupBrowser(model);
            using (var screen = new MtConsoleScreen())
            {
                var frame = new MtScreenBuffer(screen.Width, screen.Height);
                bool redraw = true;
                while (true)
                {
                    if (frame.Width != screen.Width || frame.Height != screen.Height) { frame.Resize(screen.Width, screen.Height); redraw = true; }
                    if (redraw)
                    {
                        browser.Render(frame);
                        screen.Present(frame);
                        redraw = false;
                    }
                    if (!screen.InputAvailable) { Thread.Sleep(25); continue; }
                    var input = screen.Decoder.Read();
                    if (input.Kind == MtInputKind.None) continue;
                    if (!browser.Handle(input)) break;
                    if (browser.PendingCopy != null) { screen.Copy(browser.PendingCopy); browser.PendingCopy = null; }
                    redraw = true;
                }
            }
        }

        #region Input

        /// <summary>Applies one key press or mouse event. Returns false when the user quits.</summary>
        public bool Handle(MtInput input)
        {
            _message = null;
            if (input.Kind == MtInputKind.Mouse) { HandleMouse(input); return true; }
            if (input.Kind != MtInputKind.Key) return true;
            bool ctrl = (input.Modifiers & ConsoleModifiers.Control) != 0;
            if (ctrl && (input.Key == ConsoleKey.C || input.Char == '\u0003')) return false;

            if (_help) { _help = false; return true; }
            if (_picker != PickerPurpose.None) { HandlePicker(input); return true; }
            if (_filtering) { HandleFilter(input); return true; }

            switch (input.Char)
            {
                case 'q': return false;
                case '?': _help = true; return true;
                case '1': Tab = MtBrowserTab.Browse; return true;
                case '2': OpenCompare(); return true;
                case '3':
                    if (_historyObject != null) { Tab = MtBrowserTab.History; }
                    return true;
                case 'b': OpenPicker(PickerPurpose.Browse, _snapshot); return true;
                case 'v':
                    _showVolatile = !_showVolatile;
                    RefreshContent();
                    _message = _showVolatile ? "Showing volatile properties" : "Hiding volatile properties";
                    return true;
                default: break;
            }
            if (input.Key == ConsoleKey.Escape && Tab != MtBrowserTab.Browse) { Tab = MtBrowserTab.Browse; return true; }

            switch (Tab)
            {
                case MtBrowserTab.Browse: HandleBrowse(input); break;
                case MtBrowserTab.Compare: HandleCompare(input); break;
                case MtBrowserTab.History: HandleHistory(input); break;
                default: break;
            }
            return true;
        }

        private void HandleBrowse(MtInput input)
        {
            switch (input.Char)
            {
                case '/':
                    if (_focus == 2) _focus = 1;
                    _filtering = true;
                    return;
                case 'a':
                    _showSkipped = !_showSkipped;
                    ReloadTypes(SelectedType == null ? null : SelectedType.Type);
                    _message = _showSkipped ? "Showing every type, also empty and skipped ones" : "Showing types with objects and gaps";
                    return;
                case 'h':
                    if (SelectedObject != null) OpenHistory(SelectedObject);
                    return;
                case 'y':
                    if (SelectedObject != null) { PendingCopy = _model.ReadEnvelope(SelectedObject.Sha256); _message = "Copied the object's JSON"; }
                    return;
                default: break;
            }
            switch (input.Key)
            {
                case ConsoleKey.Tab:
                    _focus = (input.Modifiers & ConsoleModifiers.Shift) != 0 ? (_focus + 2) % 3 : (_focus + 1) % 3;
                    return;
                case ConsoleKey.RightArrow:
                case ConsoleKey.Enter:
                    if (_focus < 2) _focus++;
                    return;
                case ConsoleKey.LeftArrow:
                case ConsoleKey.Backspace:
                    if (_focus > 0) _focus--;
                    return;
                default: break;
            }
            int page = Math.Max(1, _lastPaneHeight - 1);
            if (_focus == 0) { if (_types.Navigate(input, _typeRows.Count, page)) LoadObjects(); }
            else if (_focus == 1) { if (_objects.Navigate(input, _objectRows.Count, page)) LoadJson(); }
            else _json.Scroll(input, _jsonLines.Count, page);
        }

        private void HandleFilter(MtInput input)
        {
            ref string filter = ref (_focus == 0 ? ref _typeFilter : ref _objectFilter);
            if (input.Key == ConsoleKey.Escape) { filter = string.Empty; _filtering = false; }
            else if (input.Key == ConsoleKey.Enter) { _filtering = false; }
            else if (input.Key == ConsoleKey.Backspace) { if (filter.Length > 0) filter = filter.Substring(0, filter.Length - 1); }
            else if (input.Key == ConsoleKey.UpArrow || input.Key == ConsoleKey.DownArrow) { _filtering = false; HandleBrowse(input); return; }
            else if (input.Char >= ' ') filter += input.Char;
            else return;
            if (_focus == 0) ReloadTypes(SelectedType == null ? null : SelectedType.Type);
            else ReloadObjects(SelectedObject == null ? null : SelectedObject.Key);
        }

        private void HandleCompare(MtInput input)
        {
            switch (input.Char)
            {
                case 'f': OpenPicker(PickerPurpose.CompareFrom, _from); return;
                case 't': OpenPicker(PickerPurpose.CompareTo, _to); return;
                case 's': _sideBySide = !_sideBySide; return;
                case 'h':
                    var change = SelectedChange;
                    if (change != null && change.Change != MtBackupChangeKind.NotCompared)
                    {
                        OpenHistory(new MtBrowserObjectRow { Type = change.Type, Key = change.Key, Name = change.Name, Sha256 = change.ToSha256 ?? change.FromSha256 });
                    }
                    return;
                default: break;
            }
            if (input.Key == ConsoleKey.Tab || input.Key == ConsoleKey.RightArrow || input.Key == ConsoleKey.LeftArrow || input.Key == ConsoleKey.Enter)
            {
                _compareFocus = input.Key == ConsoleKey.LeftArrow ? 0 : input.Key == ConsoleKey.RightArrow || input.Key == ConsoleKey.Enter ? 1 : 1 - _compareFocus;
                return;
            }
            int page = Math.Max(1, _lastPaneHeight - 1);
            if (_compareFocus == 0) { if (_changeList.Navigate(input, _changes == null ? 0 : _changes.Length, page)) LoadChangeDiff(); }
            else _diffView.Scroll(input, _diffLines.Count, page);
        }

        private void HandleHistory(MtInput input)
        {
            if (input.Char == 'l')
            {
                _blameMode = !_blameMode;
                _historyView.Reset();
                if (_blameMode && _blame == null) _blame = _model.GetBlame(_historyObject.Type, _historyObject.Key);
                return;
            }
            if (input.Key == ConsoleKey.Tab || input.Key == ConsoleKey.RightArrow || input.Key == ConsoleKey.LeftArrow || input.Key == ConsoleKey.Enter)
            {
                _historyFocus = input.Key == ConsoleKey.LeftArrow ? 0 : input.Key == ConsoleKey.RightArrow || input.Key == ConsoleKey.Enter ? 1 : 1 - _historyFocus;
                return;
            }
            int page = Math.Max(1, _lastPaneHeight - 1);
            if (_historyFocus == 0 && !_blameMode) { if (_versionList.Navigate(input, _versions.Count, page)) LoadVersionDiff(); }
            else _historyView.Scroll(input, _blameMode ? (_blame == null ? 0 : _blame.Count) : _historyDiff.Count, page);
        }

        private void HandlePicker(MtInput input)
        {
            int count = _model.Snapshots.Length;
            if (input.Key == ConsoleKey.Escape || input.Char == 'q') { _picker = PickerPurpose.None; return; }
            if (input.Key == ConsoleKey.Enter) { ChoosePicked(); return; }
            _pickerList.Navigate(input, count, 10);
        }

        private void ChoosePicked()
        {
            int i = _pickerList.Selected;
            var purpose = _picker;
            _picker = PickerPurpose.None;
            if (i < 0 || i >= _model.Snapshots.Length) return;
            switch (purpose)
            {
                case PickerPurpose.Browse:
                    string type = SelectedType == null ? null : SelectedType.Type;
                    string key = SelectedObject == null ? null : SelectedObject.Key;
                    LoadSnapshot(i);
                    ReloadTypes(type);
                    ReloadObjects(key);
                    break;
                case PickerPurpose.CompareFrom: _from = i; RunCompare(); break;
                case PickerPurpose.CompareTo: _to = i; RunCompare(); break;
                default: break;
            }
        }

        private void HandleMouse(MtInput input)
        {
            if (_help)
            {
                if (input.Mouse == MtMouseAction.Press) { _help = false; }
                return;
            }
            foreach (var hit in _hits)
            {
                if (input.X < hit.X || input.X >= hit.X + hit.W || input.Y < hit.Y || input.Y >= hit.Y + hit.H) continue;
                if (input.Mouse == MtMouseAction.WheelUp || input.Mouse == MtMouseAction.WheelDown)
                {
                    int delta = input.Mouse == MtMouseAction.WheelUp ? -3 : 3;
                    var wheel = MtInput.FromKey(delta < 0 ? ConsoleKey.UpArrow : ConsoleKey.DownArrow);
                    for (int n = 0; n < 3; n++) hit.Wheel?.Invoke(wheel);
                    return;
                }
                if (input.Mouse == MtMouseAction.Press && input.Button == 0) { hit.Click?.Invoke(input.Y - hit.Y); return; }
            }
        }

        #endregion

        #region Data

        private void LoadSnapshot(int index)
        {
            _snapshot = index;
            ReloadTypes(null);
        }

        private void ReloadTypes(string keepType)
        {
            var all = _model.GetTypes(CurrentSnapshot.SnapshotId, _showSkipped);
            _typeRows = all.FindAll(t => _typeFilter.Length == 0 || t.Type.IndexOf(_typeFilter, StringComparison.OrdinalIgnoreCase) >= 0);
            int keep = keepType == null ? -1 : _typeRows.FindIndex(t => t.Type == keepType);
            if (keep < 0) keep = _typeRows.FindIndex(t => t.Count > 0);
            _types.Select(Math.Max(0, keep), _typeRows.Count);
            LoadObjects();
        }

        private void LoadObjects() { ReloadObjects(null); }

        private void ReloadObjects(string keepKey)
        {
            var type = SelectedType;
            var all = type == null ? new List<MtBrowserObjectRow>() : _model.GetObjects(CurrentSnapshot.SnapshotId, type.Type);
            _objectRows = all.FindAll(o => _objectFilter.Length == 0 || o.Label.IndexOf(_objectFilter, StringComparison.OrdinalIgnoreCase) >= 0 ||
                (o.Key ?? string.Empty).IndexOf(_objectFilter, StringComparison.OrdinalIgnoreCase) >= 0);
            int keep = keepKey == null ? 0 : Math.Max(0, _objectRows.FindIndex(o => string.Equals(o.Key, keepKey, StringComparison.OrdinalIgnoreCase)));
            _objects.Select(keep, _objectRows.Count);
            LoadJson();
        }

        private void LoadJson()
        {
            var obj = SelectedObject;
            var lines = obj == null ? new List<MtBrowserJsonLine>() : _model.GetJsonLines(obj.Sha256);
            _jsonLines = _showVolatile ? lines : lines.FindAll(l => !l.Volatile);
            _json.Reset();
        }

        private void RefreshContent()
        {
            LoadJson();
            if (_changes != null) LoadChangeDiff();
            if (_historyObject != null)
            {
                _blame = _blameMode ? _model.GetBlame(_historyObject.Type, _historyObject.Key) : null;
                LoadVersionDiff();
            }
        }

        private void OpenCompare()
        {
            Tab = MtBrowserTab.Compare;
            if (_changes != null) return;
            if (_model.Snapshots.Length < 2) { _message = "Compare needs two backups."; return; }
            // Newest first: compare the backup Browse shows with the one before it.
            _to = Math.Min(_snapshot, _model.Snapshots.Length - 2);
            _from = _to + 1;
            RunCompare();
        }

        private void RunCompare()
        {
            if (_from < 0 || _to < 0) return;
            _changes = _model.Compare(_model.Snapshots[_from].SnapshotId, _model.Snapshots[_to].SnapshotId);
            _changeList.Select(0, _changes.Length);
            LoadChangeDiff();
        }

        private MtBackupChange SelectedChange
        {
            get { return _changes != null && _changeList.Valid(_changes.Length) ? _changes[_changeList.Selected] : null; }
        }

        private void LoadChangeDiff()
        {
            var change = SelectedChange;
            _diffLines = change == null || change.Change == MtBackupChangeKind.NotCompared
                ? new List<MtBrowserDiffLine>()
                : _model.Diff(change.FromSha256, change.ToSha256, _showVolatile);
            _diffView.Reset();
            if (change != null && change.Change == MtBackupChangeKind.Changed)
            {
                int first = _diffLines.FindIndex(l => l.Kind != MtBrowserDiffKind.Same);
                if (first > 3) _diffView.Selected = _diffView.Top = first - 3;
            }
        }

        private void OpenHistory(MtBrowserObjectRow obj)
        {
            _historyObject = obj;
            _versions = _model.GetHistory(obj.Type, obj.Key);
            _blame = null;
            _blameMode = false;
            _historyFocus = 0;
            _versionList.Select(Math.Max(0, _versions.Count - 1), _versions.Count);
            LoadVersionDiff();
            Tab = MtBrowserTab.History;
        }

        private void LoadVersionDiff()
        {
            int i = _versionList.Selected;
            if (i < 0 || i >= _versions.Count) { _historyDiff = new List<MtBrowserDiffLine>(); return; }
            string before = i > 0 ? _versions[i - 1].Sha256 : null;
            _historyDiff = _model.Diff(before, _versions[i].Sha256, _showVolatile);
            _historyView.Reset();
            if (before != null)
            {
                int first = _historyDiff.FindIndex(l => l.Kind != MtBrowserDiffKind.Same);
                if (first > 3) _historyView.Selected = _historyView.Top = first - 3;
            }
        }

        private void OpenPicker(PickerPurpose purpose, int selected)
        {
            _picker = purpose;
            _pickerList.Select(Math.Max(0, selected), _model.Snapshots.Length);
        }

        #endregion

        #region Rendering

        private int _lastPaneHeight = 20;

        /// <summary>Draws the current screen into a frame.</summary>
        public void Render(MtScreenBuffer frame)
        {
            _hits.Clear();
            frame.Clear();
            int w = frame.Width, h = frame.Height;
            RenderHeader(frame);
            int top = 2, bottom = h - 1;
            _lastPaneHeight = Math.Max(1, bottom - top - 1);
            switch (Tab)
            {
                case MtBrowserTab.Browse: RenderBrowse(frame, top, bottom - top); break;
                case MtBrowserTab.Compare: RenderCompare(frame, top, bottom - top); break;
                case MtBrowserTab.History: RenderHistory(frame, top, bottom - top); break;
                default: break;
            }
            RenderFooter(frame);
            if (_picker != PickerPurpose.None) RenderPicker(frame);
            if (_help) RenderHelp(frame);
        }

        private void RenderHeader(MtScreenBuffer f)
        {
            f.Fill(0, 0, f.Width, 1, MtStyle.Bar);
            int x = f.Put(1, 0, "Maester Backup", MtStyle.BarKey) + 1;
            x += f.Put(x + 1, 0, " tenant " + _model.TenantId, MtStyle.Bar) + 1;
            var s = CurrentSnapshot;
            if (s != null)
            {
                string label = "  backup " + MtBackupBrowserModel.FormatTime(s.Timestamp) + " UTC" + (s.Status == "complete" ? string.Empty : " (" + s.Status + ")") +
                    "  " + (_snapshot + 1) + "/" + _model.Snapshots.Length;
                f.Put(x + 1, 0, label, MtStyle.Bar);
            }

            int tx = 0;
            tx += TabLabel(f, tx, "1 Browse", MtBrowserTab.Browse);
            tx += TabLabel(f, tx, "2 Compare", MtBrowserTab.Compare);
            if (_historyObject != null) TabLabel(f, tx, "3 History: " + Trim(_historyObject.Label, 40), MtBrowserTab.History);
        }

        private int TabLabel(MtScreenBuffer f, int x, string text, MtBrowserTab tab)
        {
            string label = " " + text + " ";
            int n = f.Put(x, 1, label, Tab == tab ? MtStyle.TabActive : MtStyle.Tab);
            var target = tab;
            _hits.Add(new HitArea(x, 1, n, 1, row =>
            {
                if (target == MtBrowserTab.Compare) OpenCompare(); else Tab = target;
            }, null));
            return n + 1;
        }

        private void RenderFooter(MtScreenBuffer f)
        {
            int y = f.Height - 1;
            f.Fill(0, y, f.Width, 1, MtStyle.Bar);
            string text;
            if (_message != null) text = _message;
            else if (_filtering) text = "Filter " + (_focus == 0 ? "types" : "objects") + ": " + (_focus == 0 ? _typeFilter : _objectFilter) + "_   Enter keep  Esc clear";
            else if (Tab == MtBrowserTab.Browse) text = "Tab/\u2190\u2192 pane  \u2191\u2193 move  / filter  b backup  h history  2 compare  v volatile  a all types  y copy  ? help  q quit";
            else if (Tab == MtBrowserTab.Compare) text = "f from  t to  \u2191\u2193 move  Tab pane  s side by side  h history  v volatile  Esc browse  q quit";
            else text = "\u2191\u2193 version  Tab pane  l line blame  v volatile  Esc browse  q quit";
            f.Put(1, y, text, MtStyle.Bar, f.Width - 2);
        }

        private void RenderBrowse(MtScreenBuffer f, int y, int h)
        {
            int w = f.Width;
            int typesW = Math.Max(20, Math.Min(40, w / 4));
            int objectsW = Math.Max(20, Math.Min(44, w / 4));
            if (typesW + objectsW + 20 > w) { typesW = w / 3; objectsW = w / 3; }
            int contentX = typesW + objectsW;

            // Types.
            string typesTitle = "Types" + (_typeFilter.Length > 0 ? " /" + _typeFilter : string.Empty);
            DrawList(f, 0, y, typesW, h, typesTitle, _focus == 0, _types, _typeRows.Count, (i, x, row, width, style) =>
            {
                var t = _typeRows[i];
                string count = t.IsGap ? StatusLabel(t.Status) : t.Count.ToString(System.Globalization.CultureInfo.InvariantCulture);
                f.Put(x, row, Trim(t.Type, width - count.Length - 1), style, width);
                f.Put(x + width - count.Length, row, count, style == MtStyle.Normal ? (t.IsGap ? MtStyle.Gap : MtStyle.Dim) : style);
            }, row => { _focus = 0; _types.Select(_types.Top + row, _typeRows.Count); LoadObjects(); });

            // Objects.
            var type = SelectedType;
            string objectsTitle = (type == null ? "Objects" : Trim(type.Type, objectsW - 12)) + (_objectFilter.Length > 0 ? " /" + _objectFilter : string.Empty);
            DrawList(f, typesW, y, objectsW, h, objectsTitle, _focus == 1, _objects, _objectRows.Count, (i, x, row, width, style) =>
            {
                f.Put(x, row, _objectRows[i].Label, style, width);
            }, row => { _focus = 1; _objects.Select(_objects.Top + row, _objectRows.Count); LoadJson(); });
            if (_objectRows.Count == 0 && type != null)
            {
                string why = type.IsGap ? "Not read: " + StatusLabel(type.Status) : "No objects";
                f.Put(typesW + 2, y + 2, why, type.IsGap ? MtStyle.Gap : MtStyle.Dim, objectsW - 3);
            }

            // Content.
            var obj = SelectedObject;
            string title = obj == null ? "Object" : Trim(obj.Label, w - contentX - 20) + (_showVolatile ? "" : "  (volatile hidden)");
            DrawFrame(f, contentX, y, w - contentX, h, title, _focus == 2);
            int innerH = h - 2;
            _json.Clamp(_jsonLines.Count, innerH);
            for (int r = 0; r < innerH && _json.Top + r < _jsonLines.Count; r++)
            {
                var line = _jsonLines[_json.Top + r];
                PutJson(f, contentX + 1, y + 1 + r, line.Text, line.Volatile ? MtStyle.Dim : MtStyle.Normal, w - contentX - 2);
            }
            _hits.Add(new HitArea(contentX, y, w - contentX, h, row => { _focus = 2; }, input => _json.Scroll(input, _jsonLines.Count, innerH)));
        }

        private void RenderCompare(MtScreenBuffer f, int y, int h)
        {
            int w = f.Width;
            f.Fill(0, y, w, 1, MtStyle.Normal);
            if (_changes == null || _from < 0)
            {
                f.Put(2, y + 1, _message ?? "Compare needs two backups.", MtStyle.Dim);
                return;
            }
            string fromLabel = "From " + MtBackupBrowserModel.FormatTime(_model.Snapshots[_from].Timestamp);
            string toLabel = "To " + MtBackupBrowserModel.FormatTime(_model.Snapshots[_to].Timestamp);
            int x = 1;
            int n = f.Put(x, y, "[f] " + fromLabel, MtStyle.Accent);
            _hits.Add(new HitArea(x, y, n, 1, r => OpenPicker(PickerPurpose.CompareFrom, _from), null));
            x += n;
            x += f.Put(x, y, "  \u2192  ", MtStyle.Dim);
            n = f.Put(x, y, "[t] " + toLabel, MtStyle.Accent);
            _hits.Add(new HitArea(x, y, n, 1, r => OpenPicker(PickerPurpose.CompareTo, _to), null));
            x += n;
            int added = 0, removed = 0, changed = 0, notCompared = 0;
            foreach (var c in _changes)
            {
                if (c.Change == MtBackupChangeKind.Added) added++;
                else if (c.Change == MtBackupChangeKind.Removed) removed++;
                else if (c.Change == MtBackupChangeKind.Changed) changed++;
                else notCompared++;
            }
            string summary = string.Format(System.Globalization.CultureInfo.InvariantCulture, "   {0} changed, {1} added, {2} removed{3}", changed, added, removed,
                notCompared > 0 ? ", " + notCompared + " types not compared" : string.Empty);
            f.Put(x, y, summary, MtStyle.Dim, w - x - 1);

            y += 1; h -= 1;
            int listW = Math.Max(28, Math.Min(60, w * 2 / 5));
            DrawList(f, 0, y, listW, h, "Changes", _compareFocus == 0, _changeList, _changes.Length, (i, cx, row, width, style) =>
            {
                var c = _changes[i];
                string mark = c.Change == MtBackupChangeKind.Added ? "+" : c.Change == MtBackupChangeKind.Removed ? "-" : c.Change == MtBackupChangeKind.Changed ? "~" : "!";
                MtStyle markStyle = style != MtStyle.Normal ? style : c.Change == MtBackupChangeKind.Added ? MtStyle.Added : c.Change == MtBackupChangeKind.Removed ? MtStyle.Removed : c.Change == MtBackupChangeKind.Changed ? MtStyle.Changed : MtStyle.Gap;
                f.Put(cx, row, mark + " ", markStyle);
                string label = c.Change == MtBackupChangeKind.NotCompared ? c.Type + "  " + c.Detail : ShortType(c.Type) + "  " + (string.IsNullOrEmpty(c.Name) ? c.Key : c.Name);
                f.Put(cx + 2, row, label, style, width - 2);
            }, row => { _compareFocus = 0; _changeList.Select(_changeList.Top + row, _changes.Length); LoadChangeDiff(); });
            if (_changes.Length == 0) f.Put(2, y + 2, "No changes between these backups.", MtStyle.Dim, listW - 3);

            var change = SelectedChange;
            string title = change == null ? "Diff" : change.Change == MtBackupChangeKind.Changed && change.Paths != null && change.Paths.Length > 0
                ? Trim("Changed: " + string.Join(", ", change.Paths), w - listW - 6)
                : change.Change.ToString();
            DrawDiff(f, listW, y, w - listW, h, title, _compareFocus == 1, _diffLines, _diffView, _sideBySide);
            if (change != null && change.Change == MtBackupChangeKind.NotCompared)
            {
                f.Put(listW + 2, y + 2, "The type was not read in full in both backups (" + change.Detail + "), so its objects were not compared.", MtStyle.Gap, w - listW - 4);
            }
        }

        private void RenderHistory(MtScreenBuffer f, int y, int h)
        {
            int w = f.Width;
            if (_historyObject == null) return;
            f.Put(1, y, ShortType(_historyObject.Type) + "  " + _historyObject.Label, MtStyle.Title, w - 2);
            string count = _versions.Count == 1 ? "1 version" : _versions.Count + " versions";
            f.Put(Math.Max(1, w - count.Length - 2), y, count, MtStyle.Dim);
            y += 1; h -= 1;

            if (_blameMode)
            {
                DrawFrame(f, 0, y, w, h, "Line blame: the backup and version in which each line last changed (volatile properties left out)", true);
                int innerH = h - 2;
                int total = _blame == null ? 0 : _blame.Count;
                _historyView.Clamp(total, innerH);
                for (int r = 0; r < innerH && _historyView.Top + r < total; r++)
                {
                    var line = _blame[_historyView.Top + r];
                    string when = MtBackupBrowserModel.FormatTime(line.Timestamp);
                    // Lines that changed after the first version stand out.
                    bool later = line.Version > 1;
                    string tag = when + " v" + line.Version;
                    f.Put(1, y + 1 + r, tag, later ? MtStyle.Changed : MtStyle.Dim);
                    f.Put(1 + tag.Length, y + 1 + r, " \u2502 ", MtStyle.Dim);
                    PutJson(f, 4 + tag.Length, y + 1 + r, line.Text, MtStyle.Normal, w - tag.Length - 5);
                }
                _hits.Add(new HitArea(0, y, w, h, null, input => _historyView.Scroll(input, total, innerH)));
                return;
            }

            int listW = Math.Max(30, Math.Min(46, w / 3));
            DrawList(f, 0, y, listW, h, "Versions", _historyFocus == 0, _versionList, _versions.Count, (i, cx, row, width, style) =>
            {
                var v = _versions[i];
                string range = v.BackupCount == 1 ? MtBackupBrowserModel.FormatTime(v.First)
                    : MtBackupBrowserModel.FormatTime(v.First).Substring(0, 10) + " \u2192 " + MtBackupBrowserModel.FormatTime(v.Last).Substring(0, 10);
                string n = v.BackupCount + "\u00d7" + (v.RemovedInSnapshotId != null ? " removed" : string.Empty);
                f.Put(cx, row, "v" + v.Version + " " + range, style, width - n.Length - 1);
                f.Put(cx + width - n.Length, row, n, style == MtStyle.Normal ? MtStyle.Dim : style);
            }, row => { _historyFocus = 0; _versionList.Select(_versionList.Top + row, _versions.Count); LoadVersionDiff(); });

            int sel = _versionList.Selected;
            string title = sel < 0 || sel >= _versions.Count ? "Version" : sel == 0 ? "v" + _versions[0].Version + ": first version"
                : "v" + _versions[sel - 1].Version + " \u2192 v" + _versions[sel].Version + (_versions[sel].Paths.Length > 0 ? "  " + string.Join(", ", _versions[sel].Paths) : string.Empty);
            DrawDiff(f, listW, y, w - listW, h, title, _historyFocus == 1, _historyDiff, _historyView, false);
        }

        private void RenderPicker(MtScreenBuffer f)
        {
            int w = Math.Min(f.Width - 4, 60), h = Math.Min(f.Height - 4, _model.Snapshots.Length + 2);
            int x = (f.Width - w) / 2, y = (f.Height - h) / 2;
            string title = _picker == PickerPurpose.Browse ? "Choose a backup" : _picker == PickerPurpose.CompareFrom ? "Compare from" : "Compare to";
            f.Fill(x, y, w, h, MtStyle.Normal);
            _hits.Clear();
            DrawList(f, x, y, w, h, title, true, _pickerList, _model.Snapshots.Length, (i, cx, row, width, style) =>
            {
                var s = _model.Snapshots[i];
                string text = MtBackupBrowserModel.FormatTime(s.Timestamp) + "  " + s.ObjectCount + " objects" + (s.GapCount > 0 ? ", " + s.GapCount + " gaps" : string.Empty);
                f.Put(cx, row, text, style, width);
                if (s.Status != "complete") f.Put(cx + width - s.Status.Length, row, s.Status, style == MtStyle.Normal ? MtStyle.Gap : style);
            }, row => { _pickerList.Select(_pickerList.Top + row, _model.Snapshots.Length); ChoosePicked(); });
        }

        private void RenderHelp(MtScreenBuffer f)
        {
            string[] lines =
            {
                "Maester Backup browser",
                "",
                "1 2 3        Browse, Compare, History",
                "Tab \u2190 \u2192      move between panes",
                "\u2191 \u2193 j k      move;  PgUp PgDn Home End",
                "/            filter types or objects",
                "b            choose the backup to browse",
                "h            history of the selected object",
                "l            line blame (in History)",
                "f t          backups to compare from and to",
                "s            side-by-side diff (in Compare)",
                "v            show or hide volatile properties",
                "a            also list empty and skipped types",
                "y            copy the object's JSON",
                "q  Ctrl+C    quit",
                "",
                "Mouse: click to select, wheel to scroll.",
                "Press any key to close.",
            };
            int w = Math.Min(f.Width - 2, 54), h = Math.Min(f.Height - 2, lines.Length + 2);
            int x = (f.Width - w) / 2, y = (f.Height - h) / 2;
            f.Fill(x, y, w, h, MtStyle.Normal);
            DrawFrame(f, x, y, w, h, "Help", true);
            for (int i = 0; i < lines.Length && i < h - 2; i++) f.Put(x + 2, y + 1 + i, lines[i], i == 0 ? MtStyle.Title : MtStyle.Normal, w - 4);
        }

        private delegate void RowPainter(int index, int x, int y, int width, MtStyle style);

        private void DrawList(MtScreenBuffer f, int x, int y, int w, int h, string title, bool focused, ListState state, int count, RowPainter paint, Action<int> click)
        {
            DrawFrame(f, x, y, w, h, title, focused);
            int innerH = h - 2, innerW = w - 2;
            state.Clamp(count, innerH);
            for (int r = 0; r < innerH && state.Top + r < count; r++)
            {
                int i = state.Top + r;
                MtStyle style = MtStyle.Normal;
                if (i == state.Selected) style = focused ? MtStyle.Selected : MtStyle.SelectedInactive;
                if (style != MtStyle.Normal) f.Fill(x + 1, y + 1 + r, innerW, 1, style);
                paint(i, x + 2, y + 1 + r, innerW - 2, style);
            }
            if (count > innerH && innerH > 0)
            {
                // A scroll bar thumb on the right border.
                int thumb = (int)((long)state.Top * (innerH - 1) / Math.Max(1, count - innerH));
                f.Put(x + w - 1, y + 1 + Math.Min(innerH - 1, thumb), "\u2588", focused ? MtStyle.TitleActive : MtStyle.Dim);
            }
            _hits.Add(new HitArea(x + 1, y + 1, innerW, innerH, row => { if (state.Top + row < count) click(row); },
                input => { if (state.Navigate(input, count, innerH)) click(state.Selected - state.Top); }));
        }

        private void DrawDiff(MtScreenBuffer f, int x, int y, int w, int h, string title, bool focused, List<MtBrowserDiffLine> lines, ListState view, bool sideBySide)
        {
            DrawFrame(f, x, y, w, h, title, focused);
            int innerH = h - 2, innerW = w - 2;
            if (!sideBySide)
            {
                view.Clamp(lines.Count, innerH);
                for (int r = 0; r < innerH && view.Top + r < lines.Count; r++)
                {
                    var l = lines[view.Top + r];
                    string mark = l.Kind == MtBrowserDiffKind.Added ? "+" : l.Kind == MtBrowserDiffKind.Removed ? "-" : " ";
                    MtStyle st = l.Kind == MtBrowserDiffKind.Added ? MtStyle.Added : l.Kind == MtBrowserDiffKind.Removed ? MtStyle.Removed : l.Volatile ? MtStyle.Dim : MtStyle.Normal;
                    f.Put(x + 1, y + 1 + r, mark, st);
                    if (st == MtStyle.Normal) PutJson(f, x + 2, y + 1 + r, l.Text, st, innerW - 1);
                    else f.Put(x + 2, y + 1 + r, l.Text, st, innerW - 1);
                }
                _hits.Add(new HitArea(x, y, w, h, null, input => view.Scroll(input, lines.Count, innerH)));
                return;
            }

            // Side by side: pair each run of removed lines with the added lines after it.
            var rows = new List<KeyValuePair<MtBrowserDiffLine, MtBrowserDiffLine>>();
            int i = 0;
            while (i < lines.Count)
            {
                if (lines[i].Kind == MtBrowserDiffKind.Same) { rows.Add(new KeyValuePair<MtBrowserDiffLine, MtBrowserDiffLine>(lines[i], lines[i])); i++; continue; }
                var removed = new List<MtBrowserDiffLine>();
                var added = new List<MtBrowserDiffLine>();
                while (i < lines.Count && lines[i].Kind == MtBrowserDiffKind.Removed) removed.Add(lines[i++]);
                while (i < lines.Count && lines[i].Kind == MtBrowserDiffKind.Added) added.Add(lines[i++]);
                for (int k = 0; k < Math.Max(removed.Count, added.Count); k++)
                    rows.Add(new KeyValuePair<MtBrowserDiffLine, MtBrowserDiffLine>(k < removed.Count ? removed[k] : null, k < added.Count ? added[k] : null));
            }
            int half = (innerW - 1) / 2;
            view.Clamp(rows.Count, innerH);
            for (int r = 0; r < innerH && view.Top + r < rows.Count; r++)
            {
                var pair = rows[view.Top + r];
                int row = y + 1 + r;
                if (pair.Key != null) f.Put(x + 1, row, pair.Key.Text, pair.Key.Kind == MtBrowserDiffKind.Removed ? MtStyle.Removed : pair.Key.Volatile ? MtStyle.Dim : MtStyle.Normal, half);
                f.Put(x + 1 + half, row, "\u2502", MtStyle.Dim);
                if (pair.Value != null) f.Put(x + 2 + half, row, pair.Value.Text, pair.Value.Kind == MtBrowserDiffKind.Added ? MtStyle.Added : pair.Value.Volatile ? MtStyle.Dim : MtStyle.Normal, innerW - half - 1);
            }
            _hits.Add(new HitArea(x, y, w, h, null, input => view.Scroll(input, rows.Count, innerH)));
        }

        private static void DrawFrame(MtScreenBuffer f, int x, int y, int w, int h, string title, bool focused)
        {
            if (w < 2 || h < 2) return;
            MtStyle border = focused ? MtStyle.Accent : MtStyle.Dim;
            f.Put(x, y, "\u250c" + new string('\u2500', w - 2) + "\u2510", border);
            for (int r = 1; r < h - 1; r++)
            {
                f.Put(x, y + r, "\u2502", border);
                f.Put(x + w - 1, y + r, "\u2502", border);
            }
            f.Put(x, y + h - 1, "\u2514" + new string('\u2500', w - 2) + "\u2518", border);
            if (!string.IsNullOrEmpty(title)) f.Put(x + 2, y, " " + title + " ", focused ? MtStyle.TitleActive : MtStyle.Title, w - 4);
        }

        /// <summary>Writes a JSON line with property names in the accent colour.</summary>
        private static void PutJson(MtScreenBuffer f, int x, int y, string text, MtStyle style, int width)
        {
            if (style != MtStyle.Normal) { f.Put(x, y, text, style, width); return; }
            int indent = 0;
            while (indent < text.Length && text[indent] == ' ') indent++;
            int colon = -1;
            if (indent < text.Length && text[indent] == '"')
            {
                // The end of the quoted name, skipping escaped quotes.
                int i = indent + 1;
                while (i < text.Length)
                {
                    if (text[i] == '\\') { i += 2; continue; }
                    if (text[i] == '"')
                    {
                        if (i + 1 < text.Length && text[i + 1] == ':') { colon = i + 1; }
                        break;
                    }
                    i++;
                }
            }
            if (colon < 0) { f.Put(x, y, text, MtStyle.Normal, width); return; }
            int n = f.Put(x, y, text.Substring(0, colon), MtStyle.Accent, width);
            if (n < width) f.Put(x + n, y, text.Substring(colon), MtStyle.Normal, width - n);
        }

        private static string StatusLabel(string status)
        {
            switch (status)
            {
                case "forbidden": return "forbidden";
                case "notLicensed": return "not licensed";
                case "failed": return "failed";
                case "skipped": return "not read";
                default: return status ?? string.Empty;
            }
        }

        private static string ShortType(string type)
        {
            return type ?? string.Empty;
        }

        private static string Trim(string text, int width)
        {
            if (text == null) return string.Empty;
            if (width <= 1) return width == 1 ? "\u2026" : string.Empty;
            return text.Length <= width ? text : text.Substring(0, width - 1) + "\u2026";
        }

        #endregion

        private enum PickerPurpose { None, Browse, CompareFrom, CompareTo }

        private sealed class HitArea
        {
            public HitArea(int x, int y, int w, int h, Action<int> click, Action<MtInput> wheel)
            {
                X = x; Y = y; W = w; H = h; Click = click; Wheel = wheel;
            }

            public readonly int X, Y, W, H;
            public readonly Action<int> Click;
            public readonly Action<MtInput> Wheel;
        }

        /// <summary>The selection and scroll position of a list or a scrolling view.</summary>
        private sealed class ListState
        {
            public int Selected;
            public int Top;
            private int _height = 10;

            public bool Valid(int count) { return Selected >= 0 && Selected < count; }

            public void Reset() { Selected = 0; Top = 0; }

            public void Select(int index, int count)
            {
                Selected = count == 0 ? 0 : Math.Max(0, Math.Min(count - 1, index));
                Clamp(count, _height);
            }

            public void Clamp(int count, int height)
            {
                _height = Math.Max(1, height);
                if (Selected >= count) Selected = Math.Max(0, count - 1);
                if (Selected < Top) Top = Selected;
                if (Selected >= Top + _height) Top = Selected - _height + 1;
                if (Top > Math.Max(0, count - _height)) Top = Math.Max(0, count - _height);
                if (Top < 0) Top = 0;
            }

            /// <summary>Moves the selection for a navigation key. Returns true when the selection changed.</summary>
            public bool Navigate(MtInput input, int count, int page)
            {
                int before = Selected;
                switch (input.Key)
                {
                    case ConsoleKey.UpArrow: Selected--; break;
                    case ConsoleKey.DownArrow: Selected++; break;
                    case ConsoleKey.PageUp: Selected -= page; break;
                    case ConsoleKey.PageDown: Selected += page; break;
                    case ConsoleKey.Home: Selected = 0; break;
                    case ConsoleKey.End: Selected = count - 1; break;
                    default:
                        if (input.Char == 'k') Selected--;
                        else if (input.Char == 'j') Selected++;
                        else if (input.Char == 'g') Selected = 0;
                        else if (input.Char == 'G') Selected = count - 1;
                        else return false;
                        break;
                }
                Selected = Math.Max(0, Math.Min(Math.Max(0, count - 1), Selected));
                Clamp(count, page);
                return Selected != before;
            }

            /// <summary>Scrolls a view (no selection) for a navigation key.</summary>
            public void Scroll(MtInput input, int count, int page)
            {
                int max = Math.Max(0, count - page);
                switch (input.Key)
                {
                    case ConsoleKey.UpArrow: Top--; break;
                    case ConsoleKey.DownArrow: Top++; break;
                    case ConsoleKey.PageUp: Top -= page; break;
                    case ConsoleKey.PageDown: Top += page; break;
                    case ConsoleKey.Home: Top = 0; break;
                    case ConsoleKey.End: Top = max; break;
                    default:
                        if (input.Char == 'k') Top--;
                        else if (input.Char == 'j') Top++;
                        else if (input.Char == 'g') Top = 0;
                        else if (input.Char == 'G') Top = max;
                        break;
                }
                Top = Math.Max(0, Math.Min(max, Top));
                Selected = Top;
                _height = Math.Max(1, page);
            }
        }
    }
}
