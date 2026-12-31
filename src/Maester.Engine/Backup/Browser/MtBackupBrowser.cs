using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;

namespace Maester.Engine.Backup.Browser
{
    /// <summary>The browser's screens.</summary>
    public enum MtBrowserTab { Browse, Compare, History, Search }

    /// <summary>
    /// The full-screen backup browser behind Show-MtBackup: Browse (types, objects, an object's JSON), Compare (the
    /// changes between two backups and each change's diff) and History (an object's versions, each diffed with the one
    /// before, and line blame). <see cref="Handle"/> and <see cref="Render"/> know nothing of the console, so tests feed
    /// keys and read frames; <see cref="Run"/> wires them to the real terminal.
    /// </summary>
    public sealed partial class MtBackupBrowser
    {
        private readonly MtBackupBrowserModel _model;
        private readonly List<HitArea> _hits = new List<HitArea>();

        // Browse.
        private int _snapshot;
        private bool _showSkipped;
        private bool _showVolatile;
        private bool _showInfo;
        private bool _detailsDrawn;
        private MtBrowserObjectInfo _info;
        private int _focus; // 0 tree, 1 objects, 2 JSON
        private readonly ListState _tree = new ListState();
        private readonly ListState _objectList = new ListState();
        private readonly ListState _json = new ListState();
        private string _filter = string.Empty;
        private string _objectFilter = string.Empty;
        private List<MtBrowserObjectRow> _typeObjects = new List<MtBrowserObjectRow>();
        private List<MtBrowserObjectRow> _objects = new List<MtBrowserObjectRow>();
        private List<TreeRow> _treeRows = new List<TreeRow>();
        private readonly HashSet<string> _openProducts = new HashSet<string>(StringComparer.Ordinal);
        private List<MtBrowserJsonLine> _jsonLines = new List<MtBrowserJsonLine>();
        private bool _filtering;
        private readonly IDictionary<string, string> _productNames;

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

        // Search.
        private bool _searchOpen { get { return Tab == MtBrowserTab.Search; } }
        private MtBrowserTab _searchReturn;
        private string _searchQuery = string.Empty;
        private int _searchScope; // 0 the selected type, 1 its product, 2 the whole backup
        private MtBackupSearch _search;
        private List<MtBrowserSearchHit> _searchHits = new List<MtBrowserSearchHit>();
        private int _searchShown = -1;
        private readonly ListState _searchList = new ListState();

        // Overlays.
        private PickerPurpose _picker = PickerPurpose.None;
        private readonly ListState _pickerList = new ListState();
        private bool _help;
        private string _message;

        public MtBackupBrowser(MtBackupBrowserModel model) : this(model, null) { }

        /// <param name="model">The store's data.</param>
        /// <param name="productNames">The name to show for each product key (entra: Entra ID); a key without one shows as itself.</param>
        public MtBackupBrowser(MtBackupBrowserModel model, IDictionary<string, string> productNames)
        {
            if (model == null) throw new ArgumentNullException(nameof(model));
            _model = model;
            _productNames = productNames ?? new Dictionary<string, string>();
            if (model.Snapshots.Length > 0) LoadSnapshot(0);
        }

        public MtBrowserTab Tab { get; private set; }

        /// <summary>Text to put on the clipboard, set by the copy key; <see cref="Run"/> sends it to the terminal.</summary>
        public string PendingCopy { get; set; }

        /// <summary>The backup Browse shows.</summary>
        public MtBackupSnapshotInfo CurrentSnapshot { get { return _model.Snapshots.Length > 0 ? _model.Snapshots[_snapshot] : null; } }

        /// <summary>The type selected in the Browse tree, or null when a product is selected.</summary>
        public MtBrowserTypeRow SelectedType { get { var row = SelectedRow; return row == null ? null : row.Type; } }

        /// <summary>The object selected in the objects pane, or null.</summary>
        public MtBrowserObjectRow SelectedObject { get { return SelectedType != null && _objectList.Valid(_objects.Count) ? _objects[_objectList.Selected] : null; } }

        /// <summary>The objects pane's rows: the selected type's objects that match its filter.</summary>
        public List<MtBrowserObjectRow> Objects { get { return _objects; } }

        /// <summary>Whether the search page is open.</summary>
        public bool SearchOpen { get { return _searchOpen; } }

        /// <summary>The search that runs or ran last, or null.</summary>
        public MtBackupSearch Search { get { return _search; } }

        /// <summary>
        /// True when something changed without a key press (a running search found more), so the screen needs drawing.
        /// </summary>
        public bool NeedsRedraw { get { return _searchOpen && _search != null && _search.Version != _searchShown; } }

        /// <summary>The rows of the Browse tree as they are shown, indented by level: products, and the types of open products.</summary>
        public List<string> TreeLabels { get { return _treeRows.ConvertAll(r => new string(' ', r.Level * 2) + r.Label); } }

        private TreeRow SelectedRow { get { return _tree.Valid(_treeRows.Count) ? _treeRows[_tree.Selected] : null; } }

        /// <summary>The changes Compare shows, or null before a comparison.</summary>
        public MtBackupChange[] Changes { get { return _changes; } }

        /// <summary>The versions History shows.</summary>
        public List<MtBrowserVersion> Versions { get { return _versions; } }

        /// <summary>Opens the browser on the console and returns when the user quits.</summary>
        public static void Run(MtBackupStore store, string tenantId) { Run(store, tenantId, null); }

        /// <summary>Opens the browser on the console, with the display name of each product, and returns when the user quits.</summary>
        public static void Run(MtBackupStore store, string tenantId, IDictionary<string, string> productNames) { Run(store, tenantId, productNames, null); }

        /// <summary>
        /// Opens the browser on the console, with the display name of each product and the host it restores through, and
        /// returns when the user quits.
        /// </summary>
        public static void Run(MtBackupStore store, string tenantId, IDictionary<string, string> productNames, MtBrowserRestoreHost restoreHost)
        {
            var model = new MtBackupBrowserModel(store, tenantId);
            if (model.Snapshots.Length == 0) throw new InvalidOperationException("The store holds no backups" + (string.IsNullOrEmpty(tenantId) ? "." : " of tenant " + tenantId + "."));
            var browser = new MtBackupBrowser(model, productNames) { RestoreHost = restoreHost };
            MtConsoleScreen.TrueColor = MtConsoleScreen.DetectTrueColor();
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
                    if (browser.HasPendingWork)
                    {
                        // Planning and restoring call PowerShell, which may write to the console: draw the whole screen again after.
                        browser.DoPendingWork();
                        screen.Invalidate();
                        while (screen.InputAvailable) screen.Decoder.Read();
                        redraw = true;
                        continue;
                    }
                    if (!screen.InputAvailable)
                    {
                        if (browser.NeedsRedraw) { redraw = true; continue; }
                        Thread.Sleep(25);
                        continue;
                    }
                    var input = screen.Decoder.Read();
                    if (input.Kind == MtInputKind.None) continue;
                    if (!browser.Handle(input)) break;
                    if (browser.PendingCopy != null) { screen.Copy(browser.PendingCopy); browser.PendingCopy = null; }
                    redraw = true;
                }
            }
            browser.StopSearch();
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
            if (_stage != RestoreStage.None) { HandleRestore(input); return true; }
            if (_picker != PickerPurpose.None) { HandlePicker(input); return true; }
            if (_searchOpen) { HandleSearch(input); return true; }
            if (_filtering) { HandleFilter(input); return true; }
            if (ctrl && (input.Key == ConsoleKey.F || input.Char == '\u0006')) { OpenSearch(); return true; }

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
                case 'r': OpenRestore(); return true;
                case 'p': OpenPropertyPicker(); return true;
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
                    // Filters the pane in use: the tree's types, or the objects of the selected type.
                    if (_focus == 2) _focus = 1;
                    if (_focus == 1 && SelectedType == null) _focus = 0;
                    _filtering = true;
                    return;
                case 's':
                    OpenSearch();
                    return;
                case 'a':
                    _showSkipped = !_showSkipped;
                    RebuildTree();
                    _message = _showSkipped ? "Showing every type, also empty and skipped ones" : "Showing types with objects and gaps";
                    return;
                case 'h':
                    if (SelectedObject != null) OpenHistory(SelectedObject);
                    return;
                case 'y':
                    if (SelectedObject != null) { PendingCopy = _model.ReadEnvelope(SelectedObject.Sha256); _message = "Copied the object's JSON"; }
                    return;
                case 'e':
                    ExpandAll(!_openAll);
                    return;
                case 'i':
                    _showInfo = !_showInfo;
                    _message = _showInfo ? "Showing the details panel" : "Hiding the details panel";
                    return;
                case 'u':
                    if (_info != null && _info.Url != null) { PendingCopy = _info.Url; _message = "Copied " + _info.Url; }
                    return;
                default: break;
            }
            int page = Math.Max(1, _lastPaneHeight - 1);
            if (input.Key == ConsoleKey.Tab)
            {
                bool back = (input.Modifiers & ConsoleModifiers.Shift) != 0;
                _focus = (_focus + (back ? 2 : 1)) % 3;
                if (_focus > 0 && SelectedType == null) _focus = 0;
                return;
            }
            if (_focus >= 1 && input.Key == ConsoleKey.Spacebar) { ToggleMark(ItemFromObject(SelectedObject)); return; }
            if (_focus == 2)
            {
                if (input.Key == ConsoleKey.LeftArrow || input.Key == ConsoleKey.Escape || input.Key == ConsoleKey.Backspace) { _focus = 1; return; }
                _json.Scroll(input, _jsonLines.Count, page);
                return;
            }
            if (_focus == 1)
            {
                switch (input.Key)
                {
                    case ConsoleKey.RightArrow:
                    case ConsoleKey.Enter:
                        if (SelectedObject != null) _focus = 2;
                        return;
                    case ConsoleKey.LeftArrow:
                    case ConsoleKey.Backspace:
                        _focus = 0;
                        return;
                    case ConsoleKey.Escape:
                        if (_objectFilter.Length > 0) { _objectFilter = string.Empty; ApplyObjectFilter(); }
                        else _focus = 0;
                        return;
                    default: break;
                }
                if (_objectList.Navigate(input, _objects.Count, page)) LoadJson();
                return;
            }
            var row = SelectedRow;
            switch (input.Key)
            {
                case ConsoleKey.RightArrow:
                case ConsoleKey.Enter:
                    if (row == null) return;
                    if (row.Type != null)
                    {
                        if (_objects.Count > 0)
                        {
                            _focus = 1;
                        }
                        return;
                    }
                    if (!row.Open) { Toggle(row, true); return; }
                    // An open product moves to its first type.
                    if (_tree.Selected + 1 < _treeRows.Count && _treeRows[_tree.Selected + 1].Level > row.Level) Select(_tree.Selected + 1);
                    return;
                case ConsoleKey.LeftArrow:
                case ConsoleKey.Backspace:
                    if (row == null) return;
                    if (row.Type == null && row.Open) { Toggle(row, false); return; }
                    // Otherwise to the product.
                    for (int i = _tree.Selected - 1; i >= 0; i--) { if (_treeRows[i].Level < row.Level) { Select(i); break; } }
                    return;
                case ConsoleKey.Spacebar:
                    if (row != null && row.Type == null) Toggle(row, !row.Open);
                    return;
                case ConsoleKey.Escape:
                    if (_filter.Length > 0) { _filter = string.Empty; RebuildTree(); }
                    return;
                default: break;
            }
            if (_tree.Navigate(input, _treeRows.Count, page)) LoadObjects();
        }

        private bool _openAll;

        private void HandleFilter(MtInput input)
        {
            bool objects = _focus == 1;
            string text = objects ? _objectFilter : _filter;
            if (input.Key == ConsoleKey.Escape) { text = string.Empty; _filtering = false; }
            else if (input.Key == ConsoleKey.Enter) { _filtering = false; return; }
            else if (input.Key == ConsoleKey.Backspace) { if (text.Length > 0) text = text.Substring(0, text.Length - 1); }
            else if (input.Key == ConsoleKey.UpArrow || input.Key == ConsoleKey.DownArrow || input.Key == ConsoleKey.PageUp || input.Key == ConsoleKey.PageDown) { _filtering = false; HandleBrowse(input); return; }
            else if (input.Char >= ' ') text += input.Char;
            else return;
            if (objects)
            {
                _objectFilter = text;
                ApplyObjectFilter();
                return;
            }
            _filter = text;
            RebuildTree();
            if (_filter.Length > 0)
            {
                // Land on the first type that matches and has objects, else the first row.
                int first = _treeRows.FindIndex(r => r.Type != null && r.Type.Count > 0);
                if (first < 0) first = _treeRows.FindIndex(r => r.Type != null);
                Select(Math.Max(0, first));
            }
        }

        private void HandleSearch(MtInput input)
        {
            int page = Math.Max(1, _lastPaneHeight - 4);
            switch (input.Key)
            {
                case ConsoleKey.Escape:
                    Tab = _searchReturn;
                    StopSearch();
                    return;
                case ConsoleKey.Enter:
                    RefreshSearchHits();
                    if (_searchList.Valid(_searchHits.Count)) GoTo(_searchHits[_searchList.Selected].Object);
                    return;
                case ConsoleKey.Tab:
                    // Widens the search: the selected type, its product, the whole backup.
                    _searchScope = (_searchScope + ((input.Modifiers & ConsoleModifiers.Shift) != 0 ? 2 : 1)) % 3;
                    if (_searchScope == 0 && SelectedType == null) _searchScope = 1;
                    StartSearch();
                    return;
                case ConsoleKey.Backspace:
                    if (_searchQuery.Length > 0) { _searchQuery = _searchQuery.Substring(0, _searchQuery.Length - 1); StartSearch(); }
                    return;
                case ConsoleKey.UpArrow:
                case ConsoleKey.DownArrow:
                case ConsoleKey.PageUp:
                case ConsoleKey.PageDown:
                    RefreshSearchHits();
                    _searchList.Navigate(input, _searchHits.Count, page);
                    return;
                default: break;
            }
            if (input.Char >= ' ' && (input.Modifiers & ConsoleModifiers.Control) == 0)
            {
                _searchQuery += input.Char;
                StartSearch();
            }
        }
        private void HandleCompare(MtInput input)
        {
            if (input.Key == ConsoleKey.Spacebar || input.Char == ' ') { ToggleMark(ItemFromChange(SelectedChange)); return; }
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
                    _snapshot = i;
                    RebuildTree();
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
            // Over a restore dialog, only its own areas answer (the wheel scrolls it).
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
            // Open the first product with objects and select its first type with objects, so the first screen shows an object.
            var first = OrderedTypes(false).Find(t => t.Count > 0);
            if (first != null) _openProducts.Add(first.Service);
            RebuildTree();
            int row = first == null ? -1 : _treeRows.FindIndex(r => r.Type != null && r.Type.Type == first.Type);
            Select(Math.Max(0, row));
        }

        /// <summary>The backup's types, products in the report's order (the order of the names given) and then the rest by name; types keep their order within a product.</summary>
        private List<MtBrowserTypeRow> OrderedTypes(bool includeEmpty)
        {
            return _model.GetTypes(CurrentSnapshot.SnapshotId, includeEmpty)
                .Select((t, index) => new { t, index })
                .OrderBy(x => ProductRank(x.t.Service))
                .ThenBy(x => ProductName(x.t.Service), StringComparer.OrdinalIgnoreCase)
                .ThenBy(x => x.index)
                .Select(x => x.t)
                .ToList();
        }

        /// <summary>
        /// Builds the rows of the tree from the backup, the open products and types and the filter, and keeps the
        /// selection on the same product, type or object where it is still shown.
        /// </summary>
        private void RebuildTree()
        {
            var keep = SelectedRow;
            var rows = new List<TreeRow>();
            var types = OrderedTypes(_showSkipped);
            bool filtered = _filter.Length > 0;
            int i = 0;
            while (i < types.Count)
            {
                string product = types[i].Service;
                var productTypes = new List<MtBrowserTypeRow>();
                while (i < types.Count && types[i].Service == product) productTypes.Add(types[i++]);

                string label = ProductName(product);
                var productRow = new TreeRow { Level = 0, Product = product, Label = label, Open = filtered || _openProducts.Contains(product) };
                foreach (var t in productTypes) { productRow.Count += t.Count; if (t.IsGap) productRow.Gaps++; }
                var children = new List<TreeRow>();
                foreach (var t in productTypes)
                {
                    if (filtered && !Matches(t.Type) && !Matches(label)) continue;
                    children.Add(new TreeRow { Level = 1, Product = product, Type = t, Label = TypeName(t.Type) });
                }
                if (filtered && children.Count == 0) continue;
                rows.Add(productRow);
                if (productRow.Open) rows.AddRange(children);
            }
            _treeRows = rows;

            int index = keep == null ? -1 : rows.FindIndex(r => r.SameAs(keep));
            if (index < 0 && keep != null) index = rows.FindIndex(r => r.Product == keep.Product);
            var keepObject = SelectedObject;
            Select(Math.Max(0, index));
            if (keepObject != null) SelectObject(keepObject.Key);
        }

        private bool Matches(string text)
        {
            return !string.IsNullOrEmpty(text) && text.IndexOf(_filter, StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private void Toggle(TreeRow row, bool open)
        {
            if (row.Type != null) return;
            if (open) _openProducts.Add(row.Product); else _openProducts.Remove(row.Product);
            RebuildTree();
        }

        private void ExpandAll(bool open)
        {
            _openAll = open;
            _openProducts.Clear();
            if (open)
            {
                foreach (var t in _model.GetTypes(CurrentSnapshot.SnapshotId, _showSkipped)) _openProducts.Add(t.Service);
            }
            RebuildTree();
        }

        private void Select(int index)
        {
            var before = SelectedType;
            _tree.Select(index, _treeRows.Count);
            var after = SelectedType;
            if (before == null || after == null || before.Type != after.Type || !ReferenceEquals(before, after)) LoadObjects();
        }

        /// <summary>Fills the objects pane with the selected type's objects, keeping its filter only for the same type.</summary>
        private void LoadObjects()
        {
            var type = SelectedType;
            string typeName = type == null ? null : type.Type;
            if (typeName != _objectsType) _objectFilter = string.Empty;
            _objectsType = typeName;
            _typeObjects = type == null ? new List<MtBrowserObjectRow>() : _model.GetObjects(CurrentSnapshot.SnapshotId, type.Type);
            ApplyObjectFilter();
        }

        private string _objectsType;

        private void ApplyObjectFilter()
        {
            _objects = _objectFilter.Length == 0 ? _typeObjects
                : _typeObjects.FindAll(o => Contains(o.Label, _objectFilter) || Contains(o.Key, _objectFilter));
            _objectList.Reset();
            LoadJson();
        }

        private static bool Contains(string text, string part)
        {
            return !string.IsNullOrEmpty(text) && text.IndexOf(part, StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private void SelectObject(string key)
        {
            int i = _objects.FindIndex(o => string.Equals(o.Key, key, StringComparison.OrdinalIgnoreCase));
            if (i < 0) return;
            _objectList.Select(i, _objects.Count);
            LoadJson();
        }

        /// <summary>Shows an object in Browse: opens its product, selects its type and the object.</summary>
        private void GoTo(MtBrowserObjectRow obj)
        {
            Tab = MtBrowserTab.Browse;
            _filter = string.Empty;
            _openProducts.Add(ProductOf(obj.Type));
            RebuildTree();
            int row = _treeRows.FindIndex(r => r.Type != null && r.Type.Type == obj.Type);
            if (row < 0) return;
            Select(row);
            _objectFilter = string.Empty;
            ApplyObjectFilter();
            SelectObject(obj.Key);
            _focus = 1;
        }

        private static string ProductOf(string type)
        {
            int i = type.IndexOf('/');
            return i > 0 ? type.Substring(0, i) : type;
        }

        private void OpenSearch()
        {
            if (Tab != MtBrowserTab.Search) _searchReturn = Tab;
            Tab = MtBrowserTab.Search;
            if (_search == null) _searchScope = SelectedType != null ? 0 : 1;
            StartSearch();
        }

        /// <summary>The types the search reads, for its scope.</summary>
        private List<string> SearchTypes()
        {
            var types = OrderedTypes(false);
            var row = SelectedRow;
            if (_searchScope == 0 && SelectedType != null) return new List<string> { SelectedType.Type };
            if (_searchScope <= 1 && row != null) return types.FindAll(t => t.Service == row.Product).ConvertAll(t => t.Type);
            return types.ConvertAll(t => t.Type);
        }

        private string SearchScopeLabel()
        {
            var row = SelectedRow;
            if (_searchScope == 0 && SelectedType != null) return ProductName(SelectedType.Service) + " \u203a " + TypeName(SelectedType.Type);
            if (_searchScope <= 1 && row != null) return ProductName(row.Product);
            return "the whole backup";
        }

        private void StartSearch()
        {
            StopSearch();
            _searchHits = new List<MtBrowserSearchHit>();
            _searchList.Reset();
            _searchShown = -1;
            if (_searchQuery.Length == 0) return;
            _search = new MtBackupSearch(_model, CurrentSnapshot.SnapshotId, SearchTypes(), _searchQuery);
            if (SynchronousSearch) _search.RunNow(); else _search.Start();
        }

        /// <summary>Runs searches on the calling thread, for tests.</summary>
        public bool SynchronousSearch { get; set; }

        /// <summary>Stops a running search.</summary>
        public void StopSearch()
        {
            if (_search != null && !_search.Done) _search.Dispose();
        }

        private void RefreshSearchHits()
        {
            if (_search == null) return;
            _searchShown = _search.Version;
            _searchHits = _search.Hits;
        }

        private string ProductName(string key)
        {
            string name;
            if (_productNames.TryGetValue(key, out name) && !string.IsNullOrEmpty(name)) return name;
            // A product the taxonomy does not name: global-secure-access is shown as Global Secure Access.
            var words = (key ?? string.Empty).Split(new[] { '-' }, StringSplitOptions.RemoveEmptyEntries);
            for (int w = 0; w < words.Length; w++) words[w] = char.ToUpperInvariant(words[w][0]) + words[w].Substring(1);
            return words.Length == 0 ? "Other" : string.Join(" ", words);
        }

        private static string Plural(int count, string noun) =>
            count.ToString(System.Globalization.CultureInfo.InvariantCulture) + " " + noun + (count == 1 ? string.Empty : "s");

        private int ProductRank(string key)
        {
            int rank = 0;
            foreach (var name in _productNames.Keys)
            {
                if (string.Equals(name, key, StringComparison.OrdinalIgnoreCase)) return rank;
                rank++;
            }
            return int.MaxValue;
        }

        /// <summary>A type without its product: entra/conditional-access-policy is conditional-access-policy.</summary>
        private static string TypeName(string type)
        {
            int i = type.IndexOf('/');
            return i > 0 ? type.Substring(i + 1) : type;
        }

        private void LoadJson()
        {
            var obj = SelectedObject;
            _info = obj == null ? null : _model.GetObjectInfo(obj.Sha256);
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
            int h = frame.Height;
            int top = RenderHeader(frame);
            int bottom = h - 1;
            _lastPaneHeight = Math.Max(1, bottom - top - 2);
            switch (Tab)
            {
                case MtBrowserTab.Browse: RenderBrowse(frame, top, bottom - top); break;
                case MtBrowserTab.Compare: RenderCompare(frame, top, bottom - top); break;
                case MtBrowserTab.History: RenderHistory(frame, top, bottom - top); break;
                case MtBrowserTab.Search: RenderSearch(frame, top, bottom - top); break;
                default: break;
            }
            RenderFooter(frame);
            if (_picker != PickerPurpose.None) RenderPicker(frame);
            if (_stage != RestoreStage.None) RenderRestore(frame);
            if (_help) RenderHelp(frame);
        }

        // The small Maester flame and wordmark, as Invoke-Maester's dashboard shows them while tests run.
        private static readonly string[] Flame = { "  \u2584\u259f   ", "\u2597\u259f\u2588\u2588 \u2596 ", "\u259f\u2588\u2588\u2580\u2588\u2588\u2599", "\u2588\u2588\u2580 \u259d\u259c\u2588", "\u259d\u2580   \u259d\u2598" };
        private static readonly string[] Wordmark = { "\u2588\u2580\u2584\u2580\u2588 \u2584\u2580\u2588 \u2588\u2580\u2580 \u2588\u2580 \u2580\u2588\u2580 \u2588\u2580\u2580 \u2588\u2580\u2588", "\u2588 \u2580 \u2588 \u2588\u2580\u2588 \u2588\u2588\u2584 \u2584\u2588  \u2588  \u2588\u2588\u2584 \u2588\u2580\u2584" };

        /// <summary>The header: the flame, the wordmark and "Backup" at the left, the tenant and backup beside it, and the tabs. Returns the first row below it.</summary>
        private int RenderHeader(MtScreenBuffer f)
        {
            var s = CurrentSnapshot;
            string backup = s == null ? string.Empty : MtBackupBrowserModel.FormatTime(s.Timestamp) + " " + MtBackupBrowserModel.FormatOffset(s.Timestamp) + (s.Status == "complete" ? string.Empty : "  " + s.Status) +
                "  \u00b7  " + (_snapshot + 1) + " of " + _model.Snapshots.Length;
            int tabsRow;
            if (f.Height >= 20 && f.Width >= 60)
            {
                for (int r = 0; r < Flame.Length; r++)
                    f.Put(1, r, Flame[r], (MtStyle)((int)MtStyle.Flame0 + r));
                int wx = 10;
                for (int r = 0; r < Wordmark.Length; r++)
                {
                    string line = Wordmark[r];
                    for (int c = 0; c < line.Length; c++)
                        f.Put(wx + c, r, line[c].ToString(), (MtStyle)((int)MtStyle.Word0 + c * 8 / line.Length));
                }
                int bx = wx + Wordmark[0].Length + 2;
                f.Put(bx, 0, "\u2588\u2580\u2584 \u2584\u2580\u2588 \u2588\u2580\u2580 \u2588\u2584\u2580 \u2588 \u2588 \u2588\u2580\u2588", MtStyle.Title);
                f.Put(bx, 1, "\u2588\u2580\u2584 \u2588\u2580\u2588 \u2588\u2584\u2584 \u2588 \u2588 \u2588\u2584\u2588 \u2588\u2580\u2580", MtStyle.Title);
                // The tenant and the backup at the top right, clear of the title.
                int minX = bx + 30;
                string name = _model.TenantName, domain = _model.TenantDomain;
                var first = new List<KeyValuePair<string, MtStyle>>();
                if (!string.IsNullOrEmpty(name)) first.Add(new KeyValuePair<string, MtStyle>(name, MtStyle.Title));
                if (!string.IsNullOrEmpty(domain)) first.Add(new KeyValuePair<string, MtStyle>((first.Count > 0 ? "  " : string.Empty) + domain, MtStyle.Normal));
                if (first.Count == 0) first.Add(new KeyValuePair<string, MtStyle>(_model.TenantId, MtStyle.Title));
                PutRight(f, 0, minX, first);
                bool named = !string.IsNullOrEmpty(name) || !string.IsNullOrEmpty(domain);
                string run = RunDetails(s);
                var backupLine = new List<KeyValuePair<string, MtStyle>> { new KeyValuePair<string, MtStyle>("Backup  ", MtStyle.Dim), new KeyValuePair<string, MtStyle>(backup, MtStyle.Normal) };
                var runLine = new List<KeyValuePair<string, MtStyle>> { new KeyValuePair<string, MtStyle>(run, MtStyle.Dim) };
                int backupRow;
                if (named)
                {
                    // Name, then the tenant ID, then the backup with its run details.
                    PutRight(f, 1, minX, new List<KeyValuePair<string, MtStyle>> { new KeyValuePair<string, MtStyle>(_model.TenantId, MtStyle.Dim) });
                    if (run.Length > 0) backupLine.Add(new KeyValuePair<string, MtStyle>("  \u00b7  " + run, MtStyle.Dim));
                    backupRow = 2;
                }
                else
                {
                    backupRow = 1;
                    if (run.Length > 0) PutRight(f, 2, wx, runLine);
                }
                int bstart = PutRight(f, backupRow, backupRow < 2 ? minX : wx, backupLine);
                _hits.Add(new HitArea(bstart + 8, backupRow, backup.Length, 1, row => OpenPicker(PickerPurpose.Browse, _snapshot), null));

                // A line's gap under the title, then the tabs and their rule (beside the flame, which runs to row 4).
                tabsRow = 3;
                f.Put(wx - 1, tabsRow + 1, new string('\u2500', f.Width - wx + 1), MtStyle.TabLine);
                RenderTabs(f, wx, tabsRow, true);
                return 5;
            }
            int x = 1;
            x += f.Put(x, 0, "\u25c6 ", MtStyle.Diamond);
            x += f.Put(x, 0, "Maester Backup", MtStyle.Title);
            x += 2;
            x += PutTenant(f, x, 0, f.Width - x - 1);
            f.Put(x, 0, "  \u00b7  " + backup, MtStyle.Dim, Math.Max(0, f.Width - x - 1));
            tabsRow = 1;
            RenderTabs(f, 1, tabsRow, false);
            return 2;
        }

        /// <summary>Writes pieces of text ending at the right edge, starting no further left than minX (cutting the end when they don't fit). Returns where they start.</summary>
        private static int PutRight(MtScreenBuffer f, int y, int minX, List<KeyValuePair<string, MtStyle>> parts)
        {
            int len = 0;
            foreach (var p in parts) len += p.Key.Length;
            int x = Math.Max(minX, f.Width - 2 - len);
            int start = x;
            foreach (var p in parts)
            {
                if (x >= f.Width - 1) break;
                x += f.Put(x, y, p.Key, p.Value, f.Width - 1 - x);
            }
            return start;
        }

        /// <summary>How long the backup took and the Maester version that made it, such as "took 3m 44s  ·  Maester 3.1.0".</summary>
        private static string RunDetails(MtBackupSnapshotInfo s)
        {
            if (s == null) return string.Empty;
            var parts = new List<string>();
            DateTime started, completed;
            var styles = System.Globalization.DateTimeStyles.AdjustToUniversal | System.Globalization.DateTimeStyles.AssumeUniversal;
            if (DateTime.TryParse(s.StartedAt, System.Globalization.CultureInfo.InvariantCulture, styles, out started) &&
                DateTime.TryParse(s.CompletedAt, System.Globalization.CultureInfo.InvariantCulture, styles, out completed) && completed >= started)
            {
                var took = completed - started;
                parts.Add("took " + (took.TotalHours >= 1 ? (int)took.TotalHours + "h " + took.Minutes + "m" : took.TotalMinutes >= 1 ? (int)took.TotalMinutes + "m " + took.Seconds + "s" : took.Seconds + "s"));
            }
            if (!string.IsNullOrEmpty(s.MaesterVersion)) parts.Add("Maester " + s.MaesterVersion);
            return string.Join("  \u00b7  ", parts);
        }

        /// <summary>The tenant's name and default domain where a backup holds them, then its ID, dimmed. Returns the columns written.</summary>
        private int PutTenant(MtScreenBuffer f, int x, int y, int width)
        {
            if (width <= 0) return 0;
            int n = 0;
            string name = _model.TenantName, domain = _model.TenantDomain;
            if (!string.IsNullOrEmpty(name)) n += f.Put(x, y, name, MtStyle.Title, width);
            if (!string.IsNullOrEmpty(domain) && width - n > 2) n += f.Put(x + n, y, (n > 0 ? "  " : string.Empty) + domain, MtStyle.Normal, width - n);
            if (width - n > 2) n += f.Put(x + n, y, (n > 0 ? "  " : string.Empty) + _model.TenantId, n > 0 ? MtStyle.Dim : MtStyle.Normal, width - n);
            return n;
        }

        /// <summary>The tab strip: an icon, the name and the key of each screen, the active one bright and underlined, and the help key at the right.</summary>
        private void RenderTabs(MtScreenBuffer f, int x, int y, bool underline)
        {
            x += TabLabel(f, x, y, "\u2261", "Browse", "1", MtBrowserTab.Browse, underline);
            x += TabLabel(f, x, y, "\u21c4", "Compare", "2", MtBrowserTab.Compare, underline);
            x += TabLabel(f, x, y, "\u25ce", "Search", "s", MtBrowserTab.Search, underline);
            if (_historyObject != null)
                TabLabel(f, x, y, "\u21ba", "History \u00b7 " + Trim(_historyObject.Label, Math.Max(8, Math.Min(40, f.Width - x - 24))), "3", MtBrowserTab.History, underline);
            const string help = "? help ";
            if (f.Width - help.Length > x + 2)
            {
                f.Put(f.Width - help.Length, y, "?", MtStyle.TabActive);
                f.Put(f.Width - help.Length + 1, y, " help", MtStyle.Dim);
                _hits.Add(new HitArea(f.Width - help.Length, y, help.Length, 1, row => { _help = true; }, null));
            }
        }

        private int TabLabel(MtScreenBuffer f, int x, int y, string icon, string name, string key, MtBrowserTab tab, bool underline)
        {
            bool active = Tab == tab;
            int n = 0;
            n += f.Put(x + n, y, " ", MtStyle.Normal);
            n += f.Put(x + n, y, icon, active ? MtStyle.Diamond : MtStyle.Dim);
            n += f.Put(x + n, y, " " + name, active ? MtStyle.TabActive : MtStyle.Tab);
            n += f.Put(x + n, y, " " + key + " ", MtStyle.Dim);
            if (underline && active) f.Put(x, y + 1, new string('\u2501', n), MtStyle.TabLineActive);
            var target = tab;
            _hits.Add(new HitArea(x, y, n, underline ? 2 : 1, row =>
            {
                if (target == MtBrowserTab.Compare) OpenCompare();
                else if (target == MtBrowserTab.Search) OpenSearch();
                else Tab = target;
            }, null));
            return n + 2;
        }

        private void RenderFooter(MtScreenBuffer f)
        {
            int y = f.Height - 1;
            f.Fill(0, y, f.Width, 1, MtStyle.Bar);
            string text;
            if (_message != null) text = _message;
            else if (_searchOpen) text = "Type to search  \u2191\u2193 move  Enter show  Tab wider or narrower  Esc close";
            else if (_filtering) text = "Filter " + (_focus == 1 ? "objects" : "types") + ": " + (_focus == 1 ? _objectFilter : _filter) + "_   Enter keep  Esc clear";
            else if (Tab == MtBrowserTab.Browse) text = "\u2191\u2193 move  \u2192 open  \u2190 back  / filter  s search  Tab pane  b backup  h history  Space mark  r restore  p properties  i details  v volatile  y copy  ? help  q quit";
            else if (Tab == MtBrowserTab.Compare) text = "f from  t to  \u2191\u2193 move  Tab pane  Space mark  r restore to From  p properties  s side by side  h history  v volatile  Esc browse  q quit";
            else text = "\u2191\u2193 version  Tab pane  r restore this version  p properties  l line blame  v volatile  Esc browse  q quit";
            f.Put(1, y, text, MtStyle.Bar, f.Width - 2);
        }

        private void RenderBrowse(MtScreenBuffer f, int y, int h)
        {
            int w = f.Width;
            // The details panel along the bottom, when it is on (i) and the screen has room for it.
            const int detailsH = 6;
            _detailsDrawn = _showInfo && h >= detailsH + 10;
            if (_detailsDrawn)
            {
                h -= detailsH;
                RenderDetails(f, 0, y + h, w, detailsH);
            }
            int treeW = Math.Max(26, Math.Min(42, w * 26 / 100));
            int listW = Math.Max(26, Math.Min(52, w * 28 / 100));
            if (treeW + listW + 24 > w) { treeW = Math.Max(16, w / 4); listW = Math.Max(16, w / 3); }

            string title = "Backup" + (_filter.Length > 0 ? "  /" + _filter : string.Empty);
            DrawList(f, 0, y, treeW, h, title, _focus == 0, _tree, _treeRows.Count, (i, x, row, width, style) =>
            {
                var r = _treeRows[i];
                int indent = r.Level * 2;
                string arrow = r.Type != null ? "\u00b7 " : r.Open ? "\u25be " : "\u25b8 ";
                string right;
                MtStyle rightStyle = MtStyle.Dim;
                if (r.Level == 0) { right = Count(r.Count) + (r.Gaps > 0 ? "  \u26a0" + r.Gaps : string.Empty); if (r.Gaps > 0) rightStyle = MtStyle.Gap; }
                else { right = r.Type.IsGap ? StatusLabel(r.Type.Status) : Count(r.Type.Count); if (r.Type.IsGap) rightStyle = MtStyle.Gap; }
                MtStyle labelStyle = style != MtStyle.Normal ? style : r.Level == 0 ? MtStyle.Title : MtStyle.Normal;
                f.Put(x + indent, row, arrow, style != MtStyle.Normal ? style : r.Level == 0 ? MtStyle.Diamond : MtStyle.Dim);
                f.Put(x + indent + 2, row, Trim(r.Label, width - indent - 3 - right.Length), labelStyle);
                f.Put(x + width - right.Length, row, right, style == MtStyle.Normal ? rightStyle : style);
            }, row =>
            {
                _focus = 0;
                Select(_tree.Top + row);
                var r = SelectedRow;
                // A click on a product opens or closes it.
                if (r != null && r.Type == null) Toggle(r, !r.Open);
            });

            // The objects of the selected type. Only the rows on screen are drawn, so a type with 100,000 users scrolls as fast as one with ten.
            var type = SelectedType;
            int listX = treeW;
            if (type == null)
            {
                DrawFrame(f, listX, y, listW, h, "Objects", false);
                f.Put(listX + 2, y + 2, "Choose a type.", MtStyle.Dim, listW - 4);
            }
            else
            {
                // The type's name is selected in the tree beside it, so the title gives the count and the filter.
                string listTitle = _objectFilter.Length > 0
                    ? Count(_objects.Count) + " of " + Count(_typeObjects.Count) + "  /" + _objectFilter
                    : "Objects  " + Count(_typeObjects.Count);
                string snapshotId = CurrentSnapshot.SnapshotId;
                bool anyMarked = _marks.Count > 0 && _marks[0].SnapshotId == snapshotId;
                DrawList(f, listX, y, listW, h, listTitle, _focus == 1, _objectList, _objects.Count, (i, x, row, width, style) =>
                {
                    if (anyMarked)
                    {
                        bool marked = IsMarked(type.Type, _objects[i].Key, snapshotId);
                        f.Put(x, row, marked ? "✓ " : "  ", style == MtStyle.Normal ? MtStyle.Accent : style);
                        f.Put(x + 2, row, Trim(_objects[i].Label, width - 2), style);
                        return;
                    }
                    f.Put(x, row, Trim(_objects[i].Label, width), style);
                }, row =>
                {
                    int index = _objectList.Top + row;
                    bool again = _focus == 1 && index == _objectList.Selected;
                    _focus = 1;
                    _objectList.Select(index, _objects.Count);
                    LoadJson();
                    if (again) _focus = 2;
                });
                if (_objects.Count == 0)
                {
                    string why = type.IsGap ? "Not read in this backup: " + StatusLabel(type.Status) + "." : _objectFilter.Length > 0 ? "Nothing matches /" + _objectFilter + "." : "No objects.";
                    f.Put(listX + 2, y + 2, why, type.IsGap ? MtStyle.Gap : MtStyle.Dim, listW - 4);
                }
            }

            int contentX = treeW + listW;
            var current = SelectedRow;
            var obj = SelectedObject;
            string contentTitle = obj != null ? Trim(obj.Label, w - contentX - 24) + (_showVolatile ? string.Empty : "  \u00b7 volatile hidden")
                : current == null ? "Object" : current.Type != null ? current.Type.Type : current.Label;
            DrawFrame(f, contentX, y, w - contentX, h, contentTitle, _focus == 2);
            int innerH = h - 2, innerW = w - contentX - 4;
            if (obj == null)
            {
                RenderSummary(f, contentX + 2, y + 1, innerW, innerH, current);
                return;
            }
            // Where it was read from, above the JSON.
            int top = y + 1;
            bool detailsShown = _detailsDrawn;
            if (_info != null && _info.Url != null && !detailsShown)
            {
                int n = f.Put(contentX + 2, top, "GET ", MtStyle.Diamond);
                f.Put(contentX + 2 + n, top, _info.Url, MtStyle.Dim, innerW - n);
                top++;
                f.Put(contentX + 1, top, new string('\u2500', w - contentX - 2), MtStyle.TabLine);
                top++;
                innerH -= 2;
            }
            string gap;
            if (SelectedType != null && SelectedType.ObjectGaps.TryGetValue(obj.Key ?? string.Empty, out gap))
            {
                f.Put(contentX + 2, top, "\u26a0 Not all of it was read: " + gap, MtStyle.Gap, innerW);
                top++;
                innerH--;
            }
            _json.Clamp(_jsonLines.Count, innerH);
            for (int r = 0; r < innerH && _json.Top + r < _jsonLines.Count; r++)
            {
                var line = _jsonLines[_json.Top + r];
                PutJson(f, contentX + 2, top + r, line.Text, line.Volatile ? MtStyle.Dim : MtStyle.Normal, innerW);
            }
            ScrollThumb(f, contentX + (w - contentX) - 1, top - 1, innerH, _json.Top, _jsonLines.Count, _focus == 2);
            _hits.Add(new HitArea(contentX, y, w - contentX, h, row => { _focus = 2; }, input => _json.Scroll(input, _jsonLines.Count, innerH)));
        }

        private string CurrentSnapshotLabel()
        {
            var s = CurrentSnapshot;
            return s == null ? string.Empty : "\u00b7 backup of " + MtBackupBrowserModel.FormatTime(s.Timestamp);
        }

        /// <summary>
        /// The details panel (i turns it on and off): what the backup recorded about the selected object besides its
        /// JSON, or about the selected type, in two columns.
        /// </summary>
        private void RenderDetails(MtScreenBuffer f, int x, int y, int w, int h)
        {
            DrawFrame(f, x, y, w, h, "Details", false);
            var left = new List<KeyValuePair<string, string>>();
            var right = new List<KeyValuePair<string, string>>();
            var obj = SelectedObject;
            var type = SelectedType;
            if (obj != null)
            {
                left.Add(new KeyValuePair<string, string>("Read from", _info == null || _info.Url == null ? "(not recorded)" : "GET " + _info.Url));
                left.Add(new KeyValuePair<string, string>("Volatile", _info == null || _info.Volatile.Count == 0 ? "none" : string.Join(", ", _info.Volatile)));
                left.Add(new KeyValuePair<string, string>("Stored as", "objects/" + obj.Sha256));
                string gap;
                if (type != null && type.ObjectGaps.TryGetValue(obj.Key ?? string.Empty, out gap)) left.Add(new KeyValuePair<string, string>("Not read", gap));
                right.Add(new KeyValuePair<string, string>("ID", string.IsNullOrEmpty(obj.Key) ? "(one per tenant)" : obj.Key));
                right.Add(new KeyValuePair<string, string>("API version", _info == null || _info.ApiVersion == null ? "(not recorded)" : _info.ApiVersion));
                right.Add(new KeyValuePair<string, string>("Content hash", _info == null ? string.Empty : _info.ContentHash ?? string.Empty));
                var versions = _model.GetHistory(obj.Type, obj.Key);
                if (versions.Count > 0)
                {
                    right.Add(new KeyValuePair<string, string>("History", Plural(versions.Count, "version") + ", first backed up " + MtBackupBrowserModel.FormatTime(versions[0].First)));
                }
            }
            else if (type != null)
            {
                left.Add(new KeyValuePair<string, string>("Type", type.Type));
                left.Add(new KeyValuePair<string, string>("Status", StatusLabel(type.Status)));
                if (!string.IsNullOrEmpty(type.GapDetail)) left.Add(new KeyValuePair<string, string>("Why", type.GapDetail));
                right.Add(new KeyValuePair<string, string>("Objects", Count(type.Count)));
                if (type.ObjectGaps.Count > 0) right.Add(new KeyValuePair<string, string>("Part read", Plural(type.ObjectGaps.Count, "object")));
            }
            else
            {
                var s = CurrentSnapshot;
                left.Add(new KeyValuePair<string, string>("Backup", s == null ? string.Empty : s.SnapshotId));
                left.Add(new KeyValuePair<string, string>("Run", RunDetails(s)));
                right.Add(new KeyValuePair<string, string>("Objects", s == null ? string.Empty : Count(s.ObjectCount)));
                right.Add(new KeyValuePair<string, string>("Gaps", s == null ? string.Empty : Count(s.GapCount)));
            }
            int inner = h - 2;
            int colW = (w - 4) * 3 / 5;
            PutDetailRows(f, x + 2, y + 1, colW - 2, inner, left);
            PutDetailRows(f, x + 2 + colW, y + 1, w - 4 - colW, inner, right);
        }

        private static void PutDetailRows(MtScreenBuffer f, int x, int y, int w, int h, List<KeyValuePair<string, string>> rows)
        {
            const int labelW = 13;
            for (int r = 0; r < rows.Count && r < h; r++)
            {
                f.Put(x, y + r, rows[r].Key, MtStyle.Dim, labelW);
                f.Put(x + labelW, y + r, rows[r].Value, rows[r].Key == "Not read" || rows[r].Key == "Why" ? MtStyle.Gap : MtStyle.Normal, Math.Max(0, w - labelW));
            }
        }

        private static string Count(int n) => n.ToString("N0", System.Globalization.CultureInfo.InvariantCulture);

        /// <summary>The search page: the text, how wide it looks, how far it has got, and what it found so far.</summary>
        private void RenderSearch(MtScreenBuffer f, int y, int h)
        {
            RefreshSearchHits();
            int x = 0, w = f.Width;
            DrawFrame(f, x, y, w, h, "Search " + CurrentSnapshotLabel(), true);
            int ix = x + 2, iw = w - 4, row = y + 1;

            // The text, in a box of its own.
            f.Put(ix, row, "\u203a ", MtStyle.Diamond);
            int n = f.Put(ix + 2, row, _searchQuery, MtStyle.Title, iw - 4);
            f.Put(ix + 2 + n, row, "\u2588", MtStyle.Accent);
            row++;

            // The scope, as three choices.
            int sx = ix;
            sx += f.Put(sx, row, "in  ", MtStyle.Dim);
            string[] scopes = { SelectedType != null ? TypeName(SelectedType.Type) : null, SelectedRow != null ? ProductName(SelectedRow.Product) : null, "Whole backup" };
            for (int i = 0; i < scopes.Length; i++)
            {
                if (scopes[i] == null) continue;
                bool on = _searchScope == i || (_searchScope == 0 && SelectedType == null && i == 1);
                int len = f.Put(sx, row, " " + scopes[i] + " ", on ? MtStyle.TabActive : MtStyle.Tab);
                if (on) f.Put(sx, row + 1, new string('\u2501', len), MtStyle.TabLineActive);
                int scope = i;
                _hits.Add(new HitArea(sx, row, len, 1, r => { _searchScope = scope; StartSearch(); }, null));
                sx += len + 1;
            }
            f.Put(sx + 1, row, "Tab", MtStyle.Dim);
            row += 2;

            // Progress.
            string status;
            MtStyle statusStyle = MtStyle.Dim;
            if (_searchQuery.Length == 0) status = "Type a name, an ID, a UPN or any value: Maester looks inside every object in " + SearchScopeLabel() + ".";
            else if (_search == null) status = string.Empty;
            else
            {
                string found = _search.Found == 0 ? "nothing found yet" : (_search.Found == 1 ? "1 match" : Count(_search.Found) + " matches");
                if (_search.Done && _search.Error != null)
                {
                    status = "The search stopped: " + _search.Error;
                    statusStyle = MtStyle.Removed;
                }
                else if (_search.Done)
                {
                    status = "Searched " + Count(_search.Total) + " objects in " + _search.Elapsed.TotalSeconds.ToString("0.0", System.Globalization.CultureInfo.InvariantCulture) + " s  \u00b7  " +
                        (_search.Found == 0 ? "no matches" : found) + (_search.Found > _searchHits.Count ? "  (showing the first " + Count(_searchHits.Count) + ")" : string.Empty);
                }
                else
                {
                    int pct = _search.Total == 0 ? 0 : (int)(100L * _search.Searched / _search.Total);
                    status = "Searching " + Count(_search.Searched) + " of " + Count(_search.Total) + " objects  " + pct + "%  \u00b7  " + found;
                    statusStyle = MtStyle.Accent;
                    // A thin bar for the progress.
                    int barW = Math.Min(30, iw / 4);
                    int filled = (int)((long)barW * pct / 100);
                    f.Put(ix + iw - barW, row, new string('\u2501', filled), MtStyle.TabLineActive);
                    f.Put(ix + iw - barW + filled, row, new string('\u2500', barW - filled), MtStyle.TabLine);
                }
            }
            f.Put(ix, row, status, statusStyle, iw - 32);
            row++;
            f.Put(x + 1, row, new string('\u2500', w - 2), MtStyle.TabLine);
            row++;

            // The results, as they come.
            int listH = y + h - 1 - row;
            _searchList.Clamp(_searchHits.Count, listH);
            // Columns as wide as what they show on this page, so the matched value gets the room.
            int typeW = 6, nameW = 6;
            for (int r = 0; r < listH && _searchList.Top + r < _searchHits.Count; r++)
            {
                var hit = _searchHits[_searchList.Top + r];
                typeW = Math.Max(typeW, TypeName(hit.Object.Type).Length + 2);
                nameW = Math.Max(nameW, hit.Object.Label.Length + 2);
            }
            typeW = Math.Min(typeW, Math.Min(32, iw / 4));
            nameW = Math.Min(nameW, Math.Min(44, iw / 3));
            for (int r = 0; r < listH && _searchList.Top + r < _searchHits.Count; r++)
            {
                int i = _searchList.Top + r;
                var hit = _searchHits[i];
                bool selected = i == _searchList.Selected;
                MtStyle style = selected ? MtStyle.Selected : MtStyle.Normal;
                if (selected) f.Fill(x + 1, row + r, w - 2, 1, style);
                f.Put(ix, row + r, Trim(TypeName(hit.Object.Type), typeW - 1), selected ? style : MtStyle.Dim);
                f.Put(ix + typeW, row + r, Trim(hit.Object.Label, nameW - 1), selected ? style : MtStyle.Title);
                if (hit.Field != "name")
                {
                    int mx = ix + typeW + nameW;
                    int mw = iw - typeW - nameW;
                    int used = f.Put(mx, row + r, Trim(hit.Field, Math.Max(4, Math.Min(hit.Field.Length, mw / 2))) + "  ", selected ? style : MtStyle.Dim);
                    PutHighlighted(f, mx + used, row + r, hit.Value, _searchQuery, mw - used, selected ? style : MtStyle.Normal);
                }
            }
            int top = row;
            _hits.Add(new HitArea(x + 1, top, w - 2, listH, r =>
            {
                int i = _searchList.Top + r;
                if (i >= _searchHits.Count) return;
                if (i == _searchList.Selected) GoTo(_searchHits[i].Object);
                else _searchList.Select(i, _searchHits.Count);
            }, input => _searchList.Navigate(input, _searchHits.Count, listH)));
        }

        /// <summary>Writes text with the part that matches the search in the accent colour.</summary>
        private static void PutHighlighted(MtScreenBuffer f, int x, int y, string text, string query, int width, MtStyle style)
        {
            if (width <= 0 || string.IsNullOrEmpty(text)) return;
            int at = string.IsNullOrEmpty(query) ? -1 : text.IndexOf(query, StringComparison.OrdinalIgnoreCase);
            // Keep the match in view when the value is long.
            if (at > width - query.Length - 4 && at > 0)
            {
                int cut = Math.Min(at - 4, text.Length - width + 1);
                if (cut > 0) { text = "\u2026" + text.Substring(cut + 1); at -= cut; }
            }
            text = Trim(text, width);
            if (at < 0 || at >= text.Length) { f.Put(x, y, text, style); return; }
            int len = Math.Min(query.Length, text.Length - at);
            f.Put(x, y, text.Substring(0, at), style);
            f.Put(x + at, y, text.Substring(at, len), style == MtStyle.Normal ? MtStyle.Accent : style);
            f.Put(x + at + len, y, text.Substring(at + len), style);
        }

        /// <summary>What the content pane shows for a product or a type: what it holds, and the gaps.</summary>
        private void RenderSummary(MtScreenBuffer f, int x, int y, int w, int h, TreeRow row)
        {
            if (row == null) { f.Put(x, y + 1, "This backup holds no objects.", MtStyle.Dim, w); return; }
            int r = y + 1;
            if (row.Type == null)
            {
                f.Put(x, r++, row.Label, MtStyle.Title, w);
                var types = _model.GetTypes(CurrentSnapshot.SnapshotId, _showSkipped).FindAll(t => t.Service == row.Product);
                f.Put(x, r++, Plural(types.Count, "type") + ", " + Plural(row.Count, "object") + (row.Gaps > 0 ? ", " + row.Gaps + " not read in full" : string.Empty), MtStyle.Dim, w);
                r++;
                foreach (var t in types)
                {
                    if (r >= y + h) break;
                    string right = t.IsGap ? StatusLabel(t.Status) : t.Count.ToString(System.Globalization.CultureInfo.InvariantCulture);
                    f.Put(x, r, Trim(TypeName(t.Type), w - right.Length - 2), MtStyle.Normal);
                    f.Put(x + w - right.Length, r, right, t.IsGap ? MtStyle.Gap : MtStyle.Dim);
                    r++;
                }
            }
            else
            {
                f.Put(x, r++, row.Type.Type, MtStyle.Title, w);
                if (row.Type.IsGap)
                {
                    f.Put(x, r++, "Not read in this backup: " + StatusLabel(row.Type.Status) + ".", MtStyle.Gap, w);
                    if (!string.IsNullOrEmpty(row.Type.GapDetail)) f.Put(x, r++, row.Type.GapDetail, MtStyle.Normal, w);
                    f.Put(x, r++, "Its objects are not in the backup, and Compare does not report them as removed.", MtStyle.Dim, w);
                }
                else f.Put(x, r++, Plural(row.Type.Count, "object"), MtStyle.Dim, w);
            }
            if (r + 1 < y + h) f.Put(x, Math.Min(y + h - 1, r + 1), "\u2192 or Enter opens it.", MtStyle.Dim, w);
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
                var marked = MarkOf(ItemFromChange(c));
                int lx = cx + 2;
                if (marked != null) { lx += f.Put(lx, row, "✓ ", style == MtStyle.Normal ? MtStyle.Accent : style); }
                string label = c.Change == MtBackupChangeKind.NotCompared ? c.Type + "  " + c.Detail : ShortType(c.Type) + "  " + (string.IsNullOrEmpty(c.Name) ? c.Key : c.Name);
                if (marked != null && marked.Properties.Length > 0) label += "  (" + marked.Properties.Length + (marked.Properties.Length == 1 ? " property)" : " properties)");
                f.Put(lx, row, label, style, width - (lx - cx));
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
                "Tab          move between panes",
                "\u2191 \u2193 j k      move;  PgUp PgDn Home End",
                "\u2192 Enter      open a product; go to objects, then JSON",
                "\u2190 Backspace  back a pane; close a product",
                "Space        open or close;  e  open or close all",
                "/            filter the types, or the objects",
                "s  Ctrl+F    search inside objects (a UPN, an ID...)",
                "b            choose the backup to browse",
                "h            history of the selected object",
                "l            line blame (in History)",
                "f t          backups to compare from and to",
                "s            side-by-side diff (in Compare)",
                "Space        mark an object or change to restore",
                "p            choose the properties to put back",
                "r            restore the marked objects, or this one",
                "             (Compare restores to the From backup)",
                "v            show or hide volatile properties",
                "a            also list empty and skipped types",
                "y            copy the object's JSON",
                "i            details panel on or off (source, hashes...)",
                "u            copy the Graph address it was read from",
                "q  Ctrl+C    quit",
                "",
                "Mouse: click to select or open, wheel to scroll.",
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
            ScrollThumb(f, x + w - 1, y, innerH, state.Top, count, focused);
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

        /// <summary>A rounded box in the dashboard's style: a Maester red outline (bright when focused) with "\u25c6 title" in the top border.</summary>
        private static void DrawFrame(MtScreenBuffer f, int x, int y, int w, int h, string title, bool focused)
        {
            if (w < 2 || h < 2) return;
            MtStyle border = focused ? MtStyle.BorderFocus : MtStyle.Border;
            f.Put(x, y, "\u256d" + new string('\u2500', w - 2) + "\u256e", border);
            for (int r = 1; r < h - 1; r++)
            {
                f.Put(x, y + r, "\u2502", border);
                f.Put(x + w - 1, y + r, "\u2502", border);
            }
            f.Put(x, y + h - 1, "\u2570" + new string('\u2500', w - 2) + "\u256f", border);
            if (!string.IsNullOrEmpty(title) && w > 8)
            {
                int n = f.Put(x + 2, y, " \u25c6 ", focused ? MtStyle.Diamond : MtStyle.Border);
                n += f.Put(x + 2 + n, y, Trim(title, w - 8), MtStyle.Title);
                f.Put(x + 2 + n, y, " ", border);
            }
        }

        private static void ScrollThumb(MtScreenBuffer f, int x, int y, int innerH, int top, int count, bool focused)
        {
            if (count <= innerH || innerH <= 0) return;
            int thumb = (int)((long)top * (innerH - 1) / Math.Max(1, count - innerH));
            f.Put(x, y + 1 + Math.Min(innerH - 1, thumb), "\u2503", focused ? MtStyle.BorderFocus : MtStyle.Border);
        }

        /// <summary>Writes a JSON line with property names in the accent colour.</summary>
        /// <summary>
        /// Writes one line of pretty-printed JSON in the colours of VS Code's Dark+ theme: property names light blue,
        /// strings orange, numbers pale green, true, false and null blue, punctuation grey.
        /// </summary>
        private static void PutJson(MtScreenBuffer f, int x, int y, string text, MtStyle style, int width)
        {
            if (style != MtStyle.Normal) { f.Put(x, y, text, style, width); return; }
            int i = 0, col = 0;
            while (i < text.Length && col < width)
            {
                char c = text[i];
                int start = i;
                MtStyle token;
                if (c == '"')
                {
                    // A quoted string, skipping escaped quotes; a property name when a colon follows.
                    i++;
                    while (i < text.Length && text[i] != '"') i += text[i] == '\\' ? 2 : 1;
                    i = Math.Min(text.Length, i + 1);
                    token = i < text.Length && text[i] == ':' ? MtStyle.JsonKey : MtStyle.JsonString;
                }
                else if (c == '-' || char.IsDigit(c))
                {
                    while (i < text.Length && (char.IsDigit(text[i]) || "+-.eE".IndexOf(text[i]) >= 0)) i++;
                    token = MtStyle.JsonNumber;
                }
                else if (char.IsLetter(c))
                {
                    while (i < text.Length && char.IsLetter(text[i])) i++;
                    token = MtStyle.JsonLiteral;
                }
                else
                {
                    while (i < text.Length && text[i] != '"' && text[i] != '-' && !char.IsLetterOrDigit(text[i])) i++;
                    token = MtStyle.JsonPunctuation;
                }
                col += f.Put(x + col, y, text.Substring(start, i - start), token, width - col);
            }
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

        /// <summary>A row of the Browse tree: a product (level 0), a type (1) or an object (2).</summary>
        private sealed class TreeRow
        {
            public int Level;
            public string Product;
            public MtBrowserTypeRow Type;
            public string Label;
            public bool Open;
            public int Count;
            public int Gaps;

            public bool SameAs(TreeRow other)
            {
                if (other == null || other.Level != Level || other.Product != Product) return false;
                return Level == 0 || other.Type.Type == Type.Type;
            }
        }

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
