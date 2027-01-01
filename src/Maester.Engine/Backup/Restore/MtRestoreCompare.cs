using System;
using System.Linq;
using System.Collections.Generic;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Maester.Engine.Backup.Restore
{
    /// <summary>
    /// Compares a backed-up object with the live one the way a restore sees them: without the properties Graph sets
    /// itself, with null the same as missing, with keys mapped to their live values, and with unordered arrays
    /// compared as sets.
    /// </summary>
    public static class MtRestoreCompare
    {
        /// <summary>
        /// Returns the object, normalised for comparison: read-only and volatile properties (dotted paths, through
        /// arrays too) and OData annotations other than <c>@odata.type</c> left out, null values left out, string values
        /// that equal a key in <paramref name="keyMap"/> replaced with the mapped key, and the recipe's unordered arrays
        /// sorted. With <paramref name="withoutChildren"/>, the recipe's children properties are left out too.
        /// </summary>
        public static JsonNode Normalize(string objectJson, MtRestoreRecipe recipe, string[] volatileProperties,
            IDictionary<string, string> keyMap = null, bool withoutChildren = true)
        {
            if (recipe == null) throw new ArgumentNullException(nameof(recipe));
            if (string.IsNullOrWhiteSpace(objectJson)) return null;
            var node = JsonNode.Parse(objectJson);
            if (keyMap != null && keyMap.Count > 0) node = JsonNode.Parse(MtRestorePlan.ReplaceKeys(node.ToJsonString(), keyMap));
            foreach (string path in recipe.ReadOnly) RemovePath(node, path.Split('.'), 0);
            if (recipe.IsCmdlet && recipe.Endpoint == "teams" && node is JsonObject teamsRow)
            {
                // The Teams configuration API returns an unset text as "" or null, and flips between them after writes.
                foreach (var p in teamsRow.ToList())
                {
                    if (p.Value is JsonValue tv && tv.TryGetValue(out string ts) && ts.Length == 0) teamsRow[p.Key] = null;
                }
            }
            if (recipe.Writable.Length > 0 && node is JsonObject whole)
            {
                // Only the properties the recipe writes are compared: the rest are read-only or not taken by its cmdlets.
                var drop = new List<string>();
                foreach (var p in whole)
                {
                    if (Array.IndexOf(recipe.Writable, p.Key) < 0 && !(recipe.State != null && string.Equals(p.Key, recipe.State.Property, StringComparison.Ordinal))) drop.Add(p.Key);
                }
                foreach (string d in drop) whole.Remove(d);
            }
            foreach (string path in volatileProperties ?? Array.Empty<string>()) RemovePath(node, path.Split('.'), 0);
            if (withoutChildren)
            {
                foreach (var child in recipe.Children) RemovePath(node, new[] { child.Property }, 0);
                foreach (var collection in recipe.Collections) RemovePath(node, new[] { collection.Property }, 0);
            }
            node = Clean(node);
            foreach (string path in recipe.UnorderedArrays) SortArray(node, path.Split('.'), 0);
            return node;
        }

        /// <summary>
        /// Returns the dotted paths where the backed-up and live objects differ, in ordinal order. A property the recipe
        /// lists in <c>serverDefaults</c> is not compared when the backup has no value for it.
        /// </summary>
        public static string[] Differences(string backupJson, string liveJson, MtRestoreRecipe recipe, string[] volatileProperties,
            IDictionary<string, string> keyMap = null, bool withoutChildren = true)
        {
            var b = Normalize(backupJson, recipe, volatileProperties, keyMap, withoutChildren);
            var l = Normalize(liveJson, recipe, volatileProperties, null, withoutChildren);
            foreach (string path in recipe.ServerDefaults)
            {
                if (!HasPath(b, path.Split('.'), 0)) RemovePath(l, path.Split('.'), 0);
            }
            // A backed-up value a write never sends (omitWhen) cannot be put back, so it is not a difference either.
            if (b is JsonObject bo)
            {
                foreach (var o in recipe.OmitWhen)
                {
                    if (!bo.TryGetPropertyValue(o.Property, out JsonNode ov) || ov == null) continue;
                    if (!string.Equals(MtBackupJson.Canonicalize(ov.ToJsonString()), MtBackupJson.Canonicalize(o.Value), StringComparison.Ordinal)) continue;
                    bo.Remove(o.Property);
                    if (l is JsonObject lo2) lo2.Remove(o.Property);
                }
            }
            // A top-level property the backup does not hold at all was not read (it is not in the catalogue's $select,
            // or the API added it later), so the backup says nothing about it; an explicit null is still compared.
            if (l is JsonObject lo && JsonNode.Parse(backupJson) is JsonObject raw)
            {
                var names = new List<string>();
                foreach (var p in lo) if (!raw.ContainsKey(p.Key)) names.Add(p.Key);
                foreach (string n in names) lo.Remove(n);
            }
            var paths = new SortedSet<string>(StringComparer.Ordinal);
            Walk(b, l, string.Empty, paths);
            var result = new string[paths.Count];
            paths.CopyTo(result);
            return result;
        }

        /// <summary>The SHA-256 of the normalised object, used to tell whether a live object changed after a plan was made.</summary>
        public static string Hash(string objectJson, MtRestoreRecipe recipe, string[] volatileProperties)
        {
            var node = Normalize(objectJson, recipe, volatileProperties, null, false);
            string text = node == null ? "null" : MtBackupJson.Canonicalize(node.ToJsonString());
            return MtBackupJson.Sha256Hex(text);
        }

        /// <summary>The distinct top-level property names of dotted paths (<c>conditions.users.includeUsers[0]</c> gives <c>conditions</c>).</summary>
        public static string[] TopLevel(IEnumerable<string> paths)
        {
            var names = new SortedSet<string>(StringComparer.Ordinal);
            foreach (string p in paths ?? Array.Empty<string>())
            {
                if (string.IsNullOrEmpty(p) || p == "$") continue;
                string name;
                if (p.StartsWith("[\"", StringComparison.Ordinal))
                {
                    int end = p.IndexOf("\"]", StringComparison.Ordinal);
                    name = end > 2 ? JsonSerializer.Deserialize<string>(p.Substring(1, end)) : p;
                }
                else
                {
                    int dot = p.IndexOfAny(new[] { '.', '[' });
                    name = dot < 0 ? p : p.Substring(0, dot);
                }
                names.Add(name);
            }
            var result = new string[names.Count];
            names.CopyTo(result);
            return result;
        }

        /// <summary>
        /// The property a difference belongs to, as a restore selects it: the path up to its first array index, so
        /// <c>conditions.users.includeUsers[2]</c> gives <c>conditions.users.includeUsers</c> (a list is put back
        /// whole). Names that need quoting keep their <c>["name"]</c> form. Returns null for the root (<c>$</c>).
        /// </summary>
        public static string PropertyOf(string path)
        {
            var parts = SplitPath(path);
            return parts.Length == 0 ? null : JoinPath(parts);
        }

        /// <summary>
        /// The property names of a dotted path, up to its first array index: <c>a.b["c-d"][0].e</c> gives a, b, c-d.
        /// A path that cannot be read gives what was read before the problem.
        /// </summary>
        public static string[] SplitPath(string path)
        {
            var parts = new List<string>();
            if (string.IsNullOrEmpty(path) || path == "$" || path.StartsWith("$[", StringComparison.Ordinal)) return parts.ToArray();
            int i = path.StartsWith("$.", StringComparison.Ordinal) ? 2 : 0; // A recipe path such as $.conditions.users.
            while (i < path.Length)
            {
                char c = path[i];
                if (c == '.') { i++; continue; }
                if (c == '[')
                {
                    if (i + 1 < path.Length && path[i + 1] == '"')
                    {
                        // A quoted name: ["..."], with JSON escapes.
                        int end = i + 2;
                        while (end < path.Length)
                        {
                            if (path[end] == '\\') { end += 2; continue; } // An escape: skip the escaped character.
                            if (path[end] == '"') break;
                            end++;
                        }
                        if (end >= path.Length || end + 1 >= path.Length || path[end + 1] != ']') break;
                        try { parts.Add(JsonSerializer.Deserialize<string>(path.Substring(i + 1, end - i))); }
                        catch (JsonException) { break; }
                        i = end + 2;
                        continue;
                    }
                    break; // An array index: the property ends here.
                }
                int stop = path.IndexOfAny(new[] { '.', '[' }, i);
                if (stop < 0) stop = path.Length;
                parts.Add(path.Substring(i, stop - i));
                i = stop;
            }
            return parts.ToArray();
        }

        /// <summary>Joins property names into a dotted path, quoting names that need it (the reverse of <see cref="SplitPath"/>).</summary>
        public static string JoinPath(IEnumerable<string> parts)
        {
            string path = string.Empty;
            foreach (string p in parts ?? Array.Empty<string>()) path = Join(path, p);
            return path;
        }

        /// <summary>
        /// True when the difference at <paramref name="path"/> is in one of the selected properties: its property is a
        /// selected one or inside one, or it holds one (the whole parent differs, such as a block the live object lacks).
        /// </summary>
        public static bool IsSelected(string path, IEnumerable<string> selected)
        {
            var parts = SplitPath(path);
            if (parts.Length == 0) return false;
            foreach (string s in selected ?? Array.Empty<string>())
            {
                var want = SplitPath(s);
                if (want.Length == 0) continue;
                int n = Math.Min(want.Length, parts.Length);
                bool same = true;
                for (int i = 0; i < n; i++) if (!string.Equals(want[i], parts[i], StringComparison.Ordinal)) { same = false; break; }
                if (same) return true;
            }
            return false;
        }

        /// <summary>
        /// The differences that matter when only some properties are put back: between the live object and the live object
        /// with the selected properties taken from the backup (<see cref="WithSelected"/>). Unlike filtering
        /// <see cref="Differences"/> by <see cref="IsSelected"/>, a parent block that differs only outside the selection
        /// (such as unselected values next to a selected one) does not count.
        /// </summary>
        public static string[] SelectedDifferences(string backupJson, string liveJson, MtRestoreRecipe recipe, string[] volatileProperties,
            IDictionary<string, string> keyMap, IEnumerable<string> selected)
        {
            var backup = Normalize(backupJson, recipe, volatileProperties, keyMap, withoutChildren: true) as JsonObject ?? new JsonObject();
            var live = Normalize(liveJson, recipe, volatileProperties, null, withoutChildren: true) as JsonObject;
            var expected = WithSelected(live, backup, selected, JsonNode.Parse(backupJson) as JsonObject);
            return Differences(expected.ToJsonString(), liveJson, recipe, volatileProperties, null, withoutChildren: true);
        }

        /// <summary>
        /// The live object with the selected properties set to their values in the backup (or removed where the backup
        /// has none): what an update writes when only some properties are put back. Both objects are normalised
        /// (<see cref="Normalize"/>); neither is changed. <paramref name="rawBackup"/>, the backup as saved, keeps an explicit
        /// null that normalising drops, so a chosen property the backup held as null is cleared rather than left alone.
        /// </summary>
        public static JsonObject WithSelected(JsonObject live, JsonObject backup, IEnumerable<string> selected, JsonObject rawBackup = null)
        {
            var result = live == null ? new JsonObject() : (JsonObject)JsonNode.Parse(live.ToJsonString());
            foreach (string s in selected ?? Array.Empty<string>())
            {
                var parts = SplitPath(s);
                if (parts.Length == 0) continue;
                // An explicit null in the backup is a value to put back; a property the backup lacks is removed.
                bool held = TryGetPath(backup, parts, out JsonNode value);
                // Normalising drops nulls, so the backup as saved (rawBackup) tells an explicit null from a missing value.
                if (!held && rawBackup != null && TryGetPath(rawBackup, parts, out JsonNode rawValue) && rawValue == null) held = true;
                JsonObject parent = result;
                for (int i = 0; i < parts.Length - 1; i++)
                {
                    if (!(parent.TryGetPropertyValue(parts[i], out JsonNode next) && next is JsonObject nextObject))
                    {
                        if (!held) { parent = null; break; }
                        nextObject = new JsonObject();
                        parent[parts[i]] = nextObject;
                    }
                    parent = nextObject;
                }
                if (parent == null) continue;
                string last = parts[parts.Length - 1];
                if (!held) parent.Remove(last);
                else parent[last] = value == null ? null : JsonNode.Parse(value.ToJsonString());
            }
            return result;
        }

        /// <summary>
        /// The list a collection holds in an object, normalized the way <see cref="Normalize"/> does it (read-only and
        /// volatile paths removed, keys mapped, unordered arrays sorted): an empty array when the object has none.
        /// </summary>
        public static JsonArray CollectionValue(string objectJson, MtRestoreRecipe recipe, MtRestoreCollection collection, string[] volatileProperties,
            IDictionary<string, string> keyMap = null)
        {
            if (collection == null) throw new ArgumentNullException(nameof(collection));
            var node = Normalize(objectJson, recipe, volatileProperties, keyMap, withoutChildren: false) as JsonObject;
            if (node != null && node.TryGetPropertyValue(collection.Property, out JsonNode value) && value is JsonArray array)
            {
                return (JsonArray)JsonNode.Parse(array.ToJsonString());
            }
            return new JsonArray();
        }

        /// <summary>
        /// True when the object holds the collection's property at all (an empty list counts). A backup taken before the
        /// catalogue read the list has none, and then nothing is known about the list: a restore must not empty it.
        /// </summary>
        public static bool HasCollection(string objectJson, MtRestoreCollection collection)
        {
            if (collection == null) throw new ArgumentNullException(nameof(collection));
            if (string.IsNullOrEmpty(objectJson)) return false;
            return JsonNode.Parse(objectJson) is JsonObject obj && obj.TryGetPropertyValue(collection.Property, out JsonNode value) && value is JsonArray;
        }

        /// <summary>The collections of the recipe whose lists differ between the backup and the live object.</summary>
        public static string[] CollectionDifferences(string backupJson, string liveJson, MtRestoreRecipe recipe, string[] volatileProperties,
            IDictionary<string, string> keyMap = null)
        {
            var names = new List<string>();
            foreach (var c in recipe.Collections)
            {
                if (!HasCollection(backupJson, c)) continue;
                string want = MtBackupJson.Canonicalize(CollectionValue(backupJson, recipe, c, volatileProperties, keyMap).ToJsonString());
                string have = liveJson == null ? "[]" : MtBackupJson.Canonicalize(CollectionValue(liveJson, recipe, c, volatileProperties).ToJsonString());
                if (!string.Equals(want, have, StringComparison.Ordinal)) names.Add(c.Property);
            }
            return names.ToArray();
        }

        internal static void RemovePath(JsonNode node, string[] parts, int index)
        {
            if (node == null || index >= parts.Length) return;
            if (node is JsonArray array)
            {
                foreach (var item in array) RemovePath(item, parts, index);
                return;
            }
            if (!(node is JsonObject obj)) return;
            if (index == parts.Length - 1)
            {
                obj.Remove(parts[index]);
                return;
            }
            if (obj.TryGetPropertyValue(parts[index], out JsonNode child)) RemovePath(child, parts, index + 1);
        }

        internal static bool HasPath(JsonNode node, string[] parts, int index)
        {
            if (node == null) return false;
            if (index >= parts.Length) return true;
            if (node is JsonArray array)
            {
                foreach (var item in array) if (HasPath(item, parts, index)) return true;
                return false;
            }
            return node is JsonObject obj && obj.TryGetPropertyValue(parts[index], out JsonNode child) && child != null && HasPath(child, parts, index + 1);
        }

        /// <summary>True when the object holds the path, even as an explicit null; <paramref name="value"/> is its value.</summary>
        internal static bool TryGetPath(JsonNode node, string[] parts, out JsonNode value)
        {
            value = node;
            foreach (string part in parts)
            {
                if (!(value is JsonObject obj) || !obj.TryGetPropertyValue(part, out value)) { value = null; return false; }
            }
            return true;
        }

        internal static JsonNode GetPath(JsonNode node, string[] parts)
        {
            var current = node;
            foreach (string part in parts)
            {
                if (!(current is JsonObject obj) || !obj.TryGetPropertyValue(part, out current)) return null;
            }
            return current;
        }

        private static void SortArray(JsonNode node, string[] parts, int index)
        {
            if (node == null) return;
            if (index == parts.Length - 1)
            {
                if (node is JsonObject o && o.TryGetPropertyValue(parts[index], out JsonNode value) && value is JsonArray a)
                {
                    var items = new List<(string Key, JsonNode Node)>();
                    foreach (var item in a) items.Add((item == null ? "null" : MtBackupJson.Canonicalize(item.ToJsonString()), item));
                    items.Sort((x, y) => string.CompareOrdinal(x.Key, y.Key));
                    var sorted = new JsonArray();
                    foreach (var item in items) sorted.Add(item.Node == null ? null : JsonNode.Parse(item.Node.ToJsonString()));
                    o[parts[index]] = sorted;
                }
                else if (node is JsonArray arr)
                {
                    foreach (var item in arr) SortArray(item, parts, index);
                }
                return;
            }
            if (node is JsonArray list)
            {
                foreach (var item in list) SortArray(item, parts, index);
                return;
            }
            if (node is JsonObject obj && obj.TryGetPropertyValue(parts[index], out JsonNode child)) SortArray(child, parts, index + 1);
        }

        // Leaves out null values and OData annotations other than @odata.type, at every level.
        private static JsonNode Clean(JsonNode node)
        {
            switch (node)
            {
                case JsonObject o:
                    var copy = new JsonObject();
                    foreach (var p in o)
                    {
                        if (p.Value == null) continue;
                        // OData annotations (@odata.etag, members@odata.bind) are not settings; @odata.type is.
                        if (p.Key != "@odata.type" && p.Key.Contains("@odata.", StringComparison.Ordinal)) continue;
                        copy[p.Key] = Clean(p.Value);
                    }
                    return copy;
                case JsonArray a:
                    var list = new JsonArray();
                    foreach (var item in a) list.Add(item == null ? null : Clean(item));
                    return list;
                case null:
                    return null;
                default:
                    return JsonNode.Parse(node.ToJsonString());
            }
        }

        private static void Walk(JsonNode a, JsonNode b, string path, SortedSet<string> paths)
        {
            if (a == null && b == null) return;
            if (a is JsonObject oa && b is JsonObject ob)
            {
                var names = new SortedSet<string>(StringComparer.Ordinal);
                foreach (var p in oa) names.Add(p.Key);
                foreach (var p in ob) names.Add(p.Key);
                foreach (string name in names)
                {
                    oa.TryGetPropertyValue(name, out JsonNode va);
                    ob.TryGetPropertyValue(name, out JsonNode vb);
                    Walk(va, vb, Join(path, name), paths);
                }
                return;
            }
            if (a is JsonArray aa && b is JsonArray ab)
            {
                int n = Math.Max(aa.Count, ab.Count);
                for (int i = 0; i < n; i++)
                {
                    var va = i < aa.Count ? aa[i] : null;
                    var vb = i < ab.Count ? ab[i] : null;
                    string itemPath = (path.Length == 0 ? "$" : path) + "[" + i + "]";
                    if (i >= aa.Count || i >= ab.Count) { paths.Add(itemPath); continue; }
                    Walk(va, vb, itemPath, paths);
                }
                return;
            }
            string ta = a == null ? null : MtBackupJson.Canonicalize(a.ToJsonString());
            string tb = b == null ? null : MtBackupJson.Canonicalize(b.ToJsonString());
            if (!string.Equals(ta, tb, StringComparison.Ordinal)) paths.Add(path.Length == 0 ? "$" : path);
        }

        private static string Join(string path, string name)
        {
            bool plain = name.Length > 0 && (char.IsLetter(name[0]) || name[0] == '_' || name[0] == '$');
            if (plain)
            {
                foreach (char c in name) if (!(char.IsLetterOrDigit(c) || c == '_' || c == '$')) { plain = false; break; }
            }
            string part = plain ? name : "[" + JsonSerializer.Serialize(name) + "]";
            if (path.Length == 0) return part;
            return plain ? path + "." + part : path + part;
        }
    }
}
