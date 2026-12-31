using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Maester.Engine.Backup.Restore
{
    /// <summary>One request the emulated tenant was sent.</summary>
    public sealed class MtGraphEmulatorRequest
    {
        /// <summary>The HTTP method.</summary>
        public string Method { get; set; }

        /// <summary>The path, without the API version and the query, such as /groups/{id}.</summary>
        public string Path { get; set; }

        /// <summary>The query string, without the question mark, or empty.</summary>
        public string Query { get; set; } = string.Empty;

        /// <summary>The request body, or null.</summary>
        public string Body { get; set; }

        /// <summary>The status the emulated tenant answered with.</summary>
        public int Status { get; set; }

        /// <summary>True for a request that changes the tenant (anything but GET).</summary>
        public bool IsWrite => !string.Equals(Method, "GET", StringComparison.OrdinalIgnoreCase) &&
            // A cmdlet's Get- reads, like a GET.
            !(string.Equals(Method, "CMDLET", StringComparison.OrdinalIgnoreCase) && (Path ?? string.Empty).IndexOf("/Get-", StringComparison.OrdinalIgnoreCase) >= 0);
    }

    /// <summary>The answer of the emulated tenant.</summary>
    public sealed class MtGraphEmulatorResponse
    {
        /// <summary>The HTTP status.</summary>
        public int Status { get; set; }

        /// <summary>The JSON body, or null for 204.</summary>
        public string Body { get; set; }

        /// <summary>True when no type of the emulated tenant has the path: the scenario or the emulator lacks it.</summary>
        public bool Unrouted { get; set; }
    }

    /// <summary>A fault the emulated tenant answers a matching request with, instead of handling it.</summary>
    public sealed class MtGraphEmulatorFault
    {
        /// <summary>The HTTP method to match, or empty for any.</summary>
        public string Method { get; set; } = string.Empty;

        /// <summary>A regular expression the path (without API version and query) must match.</summary>
        public string Path { get; set; } = ".*";

        /// <summary>The status to answer with.</summary>
        public int Status { get; set; } = 500;

        /// <summary>The error body, or empty for a generic one.</summary>
        public string Body { get; set; } = string.Empty;

        /// <summary>How many matching requests get the fault; 0 means every one.</summary>
        public int Times { get; set; } = 1;

        internal int Used { get; set; }
    }

    /// <summary>A type of object the emulated tenant holds, from the backup catalogue and the restore recipe.</summary>
    public sealed class MtGraphEmulatorType
    {
        /// <summary>The catalogue type, such as entra/group.</summary>
        public string Type { get; set; }

        /// <summary>The collection path (or the singleton's path), such as /groups.</summary>
        public string Path { get; set; }

        /// <summary>True for a singleton such as the authorization policy.</summary>
        public bool Singleton { get; set; }

        /// <summary>
        /// For a type read and written with cmdlets: the noun of its cmdlets (HostedContentFilterPolicy), answered at
        /// CMDLET /&lt;endpoint&gt;/&lt;verb&gt;-&lt;noun&gt; with the parameters as the body. Null for a Graph type.
        /// </summary>
        public string CmdletNoun { get; set; }

        /// <summary>For a cmdlet type: exchange or compliance.</summary>
        public string Endpoint { get; set; }

        /// <summary>For a cmdlet type: the property that holds an object's key (Identity).</summary>
        public string KeyProperty { get; set; } = "Identity";

        /// <summary>For a cmdlet type: the parameter Get-, Set- and Remove- name their object with (Identity).</summary>
        public string IdentityParameter { get; set; } = "Identity";

        /// <summary>For a cmdlet type with an on/off state (an Exchange rule): Enable-/Disable- and New- -Enabled set it.</summary>
        public MtRestoreState State { get; set; }

        /// <summary>For a cmdlet type: the property that holds its name (Name), which New- sets and -Identity also matches.</summary>
        public string NameProperty { get; set; } = "Name";

        /// <summary>Where a create is posted when it is not the collection path (a role assignment), or null.</summary>
        public string CreatePath { get; set; }

        /// <summary>The path, with {id}, a DELETE removes an object at for good when it is not the item path, or null.</summary>
        public string RemovePath { get; set; }

        /// <summary>Other paths of a singleton, such as the path a recipe writes to.</summary>
        public string[] Aliases { get; set; } = Array.Empty<string>();

        /// <summary>The child relationships held as ids, by property, with their path such as /groups/{id}/members.</summary>
        public Dictionary<string, string> Children { get; set; } = new Dictionary<string, string>(StringComparer.Ordinal);

        /// <summary>The path of a deleted object, such as /directory/deletedItems/{id}, or null.</summary>
        /// <summary>
        /// Relationships kept as objects rather than ids (an Intune policy's assignments or settings): property to the
        /// path that lists them, with <c>{id}</c>. A write that carries the property stores it here.
        /// </summary>
        public Dictionary<string, string> ObjectChildren { get; set; } = new Dictionary<string, string>(StringComparer.Ordinal);

        /// <summary>Actions that replace an object relationship as a whole (<c>{id}/assign</c>): path to the property and the body property that holds the list.</summary>
        public Dictionary<string, string[]> Collections { get; set; } = new Dictionary<string, string[]>(StringComparer.Ordinal);

        public string DeletedPath { get; set; }

        /// <summary>The path that restores a deleted object, such as /directory/deletedItems/{id}/restore, or null.</summary>
        public string RestorePath { get; set; }

        /// <summary>True for a type with a restore recipe: a create on a collection path several types share goes to it.</summary>
        public bool Writable { get; set; }
    }

    /// <summary>
    /// An in-memory Microsoft Graph tenant that remembers writes, for restore evals with no network. Objects live at the
    /// catalogue's paths: GET reads them ($select and a displayName $filter apply), POST to a collection adds one with a
    /// new fake id, PATCH merges top-level properties, DELETE moves an object to the recycle bin, the recipe's undelete
    /// path brings it back, and children (members, owners) are lists of ids read with GET and added with POST .../$ref.
    /// Every request is logged; faults answer chosen requests with an error instead. A path no type has is answered
    /// with 404 and marked Unrouted, so a test can fail on it instead of taking it for a missing object.
    /// </summary>
    public sealed class MtGraphEmulator
    {
        private sealed class Store
        {
            public MtGraphEmulatorType Type;
            public readonly Dictionary<string, JsonObject> Live = new Dictionary<string, JsonObject>(StringComparer.OrdinalIgnoreCase);
            public readonly Dictionary<string, JsonObject> Deleted = new Dictionary<string, JsonObject>(StringComparer.OrdinalIgnoreCase);
            public readonly Dictionary<string, Dictionary<string, List<string>>> Children = new Dictionary<string, Dictionary<string, List<string>>>(StringComparer.OrdinalIgnoreCase);
            public readonly Dictionary<string, Dictionary<string, JsonNode>> Objects = new Dictionary<string, Dictionary<string, JsonNode>>(StringComparer.OrdinalIgnoreCase);
            public JsonObject Singleton;
        }

        private readonly Dictionary<string, Store> _types = new Dictionary<string, Store>(StringComparer.OrdinalIgnoreCase);
        private readonly List<MtGraphEmulatorFault> _faults = new List<MtGraphEmulatorFault>();
        private int _next;

        /// <summary>Every request, in the order it was sent.</summary>
        public List<MtGraphEmulatorRequest> Requests { get; } = new List<MtGraphEmulatorRequest>();

        /// <summary>The requests that change the tenant, in order.</summary>
        public MtGraphEmulatorRequest[] Writes => Requests.Where(r => r.IsWrite).ToArray();

        /// <summary>The requests no type had a path for.</summary>
        public List<string> Unrouted { get; } = new List<string>();

        /// <summary>The prefix of the ids POST gives new objects; the rest is a counter.</summary>
        public string NewIdPrefix { get; set; } = "fa4efa4e-eeee-4000-8000-";

        /// <summary>Adds a type of object.</summary>
        public void AddType(MtGraphEmulatorType type)
        {
            if (type == null || string.IsNullOrEmpty(type.Type) || string.IsNullOrEmpty(type.Path)) throw new ArgumentException("A type needs a name and a path.");
            _types[type.Type] = new Store { Type = type };
        }

        /// <summary>Adds a fault.</summary>
        public void AddFault(MtGraphEmulatorFault fault)
        {
            if (fault != null) _faults.Add(fault);
        }

        /// <summary>Puts an object in the tenant, or in its recycle bin. Child properties (members, owners) become its child lists.</summary>
        public void Seed(string type, string key, string json, bool deleted)
        {
            var store = StoreOf(type);
            var node = JsonNode.Parse(json) as JsonObject ?? throw new ArgumentException("An object must be a JSON object: " + type + " " + key);
            if (store.Type.Singleton)
            {
                store.Singleton = node;
                return;
            }
            if (string.IsNullOrEmpty(key)) key = node["id"]?.GetValue<string>();
            if (string.IsNullOrEmpty(key)) throw new ArgumentException("An object of " + type + " needs a key.");
            if (store.Type.CmdletNoun != null)
            {
                // A cmdlet row has no id property: its key is its Identity.
                store.Live[key] = node;
                return;
            }
            node["id"] = key;
            var children = new Dictionary<string, List<string>>(StringComparer.Ordinal);
            foreach (var property in store.Type.Children.Keys)
            {
                var ids = new List<string>();
                if (node[property] is JsonArray array)
                {
                    foreach (var item in array)
                    {
                        var id = item is JsonObject o ? o["id"]?.GetValue<string>() : item?.GetValue<string>();
                        if (!string.IsNullOrEmpty(id)) ids.Add(id);
                    }
                }
                node.Remove(property);
                children[property] = ids;
            }
            store.Children[key] = children;
            store.Objects[key] = new Dictionary<string, JsonNode>(StringComparer.Ordinal);
            TakeObjectChildren(store, key, node);
            if (deleted)
            {
                store.Deleted[key] = node;
                store.Live.Remove(key);
            }
            else
            {
                store.Live[key] = node;
                store.Deleted.Remove(key);
            }
        }

        /// <summary>The object as the tenant holds it now, with its child lists, or null when it is not there.</summary>
        public string GetObject(string type, string key)
        {
            var store = StoreOf(type);
            if (store.Type.Singleton) return store.Singleton?.ToJsonString();
            if (key == null || !store.Live.TryGetValue(key, out var node)) return null;
            var copy = (JsonObject)node.DeepClone();
            if (store.Children.TryGetValue(key, out var children))
            {
                foreach (var pair in children) copy[pair.Key] = new JsonArray(pair.Value.OrderBy(v => v, StringComparer.Ordinal).Select(v => (JsonNode)JsonValue.Create(v)).ToArray());
            }
            if (store.Objects.TryGetValue(key, out var objects))
            {
                foreach (var pair in objects) copy[pair.Key] = pair.Value?.DeepClone();
            }
            return copy.ToJsonString();
        }

        /// <summary>True when the object is in the recycle bin.</summary>
        public bool IsDeleted(string type, string key) => key != null && StoreOf(type).Deleted.ContainsKey(key);

        /// <summary>The keys of the live objects of a type.</summary>
        public string[] Keys(string type) => StoreOf(type).Live.Keys.OrderBy(k => k, StringComparer.Ordinal).ToArray();

        /// <summary>Answers a request. The URI is relative, such as beta/groups/{id}?$select=id, or absolute.</summary>
        public MtGraphEmulatorResponse Handle(string method, string uri, string body)
        {
            method = (method ?? "GET").ToUpperInvariant();
            var (path, query) = Split(uri);
            var request = new MtGraphEmulatorRequest { Method = method, Path = path, Query = query, Body = string.IsNullOrEmpty(body) ? null : body };
            Requests.Add(request);
            var response = Fault(method, path) ?? Route(method, path, query, body);
            if (response.Unrouted) Unrouted.Add(method + " " + path);
            request.Status = response.Status;
            return response;
        }

        private MtGraphEmulatorResponse Fault(string method, string path)
        {
            foreach (var fault in _faults)
            {
                if (!string.IsNullOrEmpty(fault.Method) && !string.Equals(fault.Method, method, StringComparison.OrdinalIgnoreCase)) continue;
                if (!Regex.IsMatch(path, fault.Path, RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1))) continue;
                if (fault.Times > 0 && fault.Used >= fault.Times) continue;
                fault.Used++;
                var errorBody = string.IsNullOrEmpty(fault.Body) ? Error("EmulatedFault", "The scenario answers this request with " + fault.Status + ".") : fault.Body;
                return new MtGraphEmulatorResponse { Status = fault.Status, Body = errorBody };
            }
            return null;
        }

        private MtGraphEmulatorResponse Route(string method, string path, string query, string body)
        {
            if (method == "CMDLET") return Cmdlet(path, body);
            var segments = path.Split('/');
            var stores = _types.Values.ToList();
            bool known = false;

            // The recycle bin first: its paths (/directory/deletedItems/{id}) can be shared by several types.
            foreach (var store in stores)
            {
                var type = store.Type;
                if (type.RestorePath != null && Match(type.RestorePath, segments, out var id))
                {
                    known = true;
                    if (store.Deleted.ContainsKey(id)) return Restore(store, method, id);
                }
                if (type.DeletedPath != null && Match(type.DeletedPath, segments, out id))
                {
                    known = true;
                    if (store.Deleted.TryGetValue(id, out var deleted))
                    {
                        if (method == "GET") return Ok(Select(deleted, query));
                        if (method != "DELETE") return MethodNotAllowed(method, path);
                        // Deleted for good, as an admin empties the recycle bin.
                        store.Deleted.Remove(id);
                        store.Children.Remove(id);
                        store.Objects.Remove(id);
                        return NoContent();
                    }
                }
            }
            if (known) return NotFound(path);

            foreach (var store in stores.Where(s => s.Type.Singleton))
            {
                if (Same(path, store.Type.Path) || store.Type.Aliases.Any(a => Same(path, a))) return Singleton(store, method, query, body);
            }

            // A type created and removed at other paths than it is read from (a role assignment schedule).
            foreach (var store in stores.Where(s => !s.Type.Singleton))
            {
                if (store.Type.CreatePath != null && Same(path, store.Type.CreatePath))
                {
                    if (method != "POST") return MethodNotAllowed(method, path);
                    return Collection(new List<Store> { store }, method, query, body);
                }
                // Only a DELETE: the remove path can be the item path, whose reads go on to the item route.
                if (method == "DELETE" && store.Type.RemovePath != null && Match(store.Type.RemovePath, segments, out var removeId))
                {
                    known = true;
                    if (!store.Live.ContainsKey(removeId)) continue;
                    store.Live.Remove(removeId);
                    store.Children.Remove(removeId);
                    store.Objects.Remove(removeId);
                    return NoContent();
                }
            }
            if (known && method == "DELETE") return NotFound(path);
            known = false;

            // A collection path several types share (/applications) lists them all; a create goes to a writable type.
            var collection = stores.Where(s => !s.Type.Singleton && Same(path, s.Type.Path)).ToList();
            if (collection.Count > 0) return Collection(collection, method, query, body);

            foreach (var store in stores.Where(s => !s.Type.Singleton))
            {
                var type = store.Type;
                if (Match(type.Path + "/{id}", segments, out var id))
                {
                    known = true;
                    if (store.Live.ContainsKey(id)) return Item(store, method, id, query, body);
                }
                foreach (var child in type.ObjectChildren)
                {
                    if (Match(child.Value, segments, out id))
                    {
                        known = true;
                        if (store.Live.ContainsKey(id)) return ObjectChild(store, child.Key, method, id);
                    }
                }
                foreach (var action in type.Collections)
                {
                    if (Match(action.Key, segments, out id))
                    {
                        known = true;
                        if (store.Live.ContainsKey(id)) return ReplaceCollection(store, action.Value[0], action.Value[1], method, id, body);
                    }
                }
                foreach (var child in type.Children)
                {
                    if (Match(child.Value, segments, out id))
                    {
                        known = true;
                        if (store.Live.ContainsKey(id)) return Child(store, child.Key, method, id, null);
                    }
                    if (Match(child.Value + "/$ref", segments, out id))
                    {
                        known = true;
                        if (store.Live.ContainsKey(id)) return Child(store, child.Key, method, id, body ?? string.Empty);
                    }
                    if (MatchRef(child.Value + "/{ref}/$ref", segments, out id, out var refId))
                    {
                        known = true;
                        if (store.Live.ContainsKey(id)) return RemoveChild(store, child.Key, method, id, refId);
                    }
                }
            }
            if (known) return NotFound(path);
            return new MtGraphEmulatorResponse { Status = 404, Body = Error("MaesterEmulatorNoRoute", "The emulated tenant has no type with the path " + path + ". Seed the type in the scenario, or add it to the emulator."), Unrouted = true };
        }

        private MtGraphEmulatorResponse Singleton(Store store, string method, string query, string body)
        {
            if (store.Singleton == null) return NotFound(store.Type.Path);
            switch (method)
            {
                case "GET":
                    return Ok(Select(store.Singleton, query));
                case "PATCH":
                    if (!Merge(store.Singleton, body, out var error)) return error;
                    return NoContent();
                case "PUT":
                    JsonObject replacement;
                    try { replacement = JsonNode.Parse(string.IsNullOrEmpty(body) ? "{}" : body) as JsonObject; }
                    catch (System.Text.Json.JsonException) { replacement = null; }
                    if (replacement == null) return new MtGraphEmulatorResponse { Status = 400, Body = Error("BadRequest", "The body is not a JSON object.") };
                    // PUT replaces the whole object; its id stays.
                    if (store.Singleton["id"] != null && replacement["id"] == null) replacement["id"] = store.Singleton["id"].DeepClone();
                    store.Singleton = replacement;
                    return NoContent();
                default:
                    return MethodNotAllowed(method, store.Type.Path);
            }
        }

        private MtGraphEmulatorResponse Collection(List<Store> stores, string method, string query, string body)
        {
            var store = stores.FirstOrDefault(s => s.Type.Writable) ?? stores[0];
            switch (method)
            {
                case "GET":
                    var items = stores.SelectMany(s => s.Live.Values);
                    var filter = QueryValue(query, "$filter");
                    if (!string.IsNullOrEmpty(filter))
                    {
                        var m = Regex.Match(filter, @"^\s*displayName\s+eq\s+'((?:[^']|'')*)'\s*$", RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
                        var starts = Regex.Match(filter, @"^\s*startswith\(\s*displayName\s*,\s*'((?:[^']|'')*)'\s*\)\s*$", RegexOptions.CultureInvariant | RegexOptions.IgnoreCase, TimeSpan.FromSeconds(1));
                        if (!m.Success && !starts.Success)
                        {
                            return new MtGraphEmulatorResponse { Status = 400, Body = Error("MaesterEmulatorFilter", "The emulated tenant filters only on displayName eq '...' and startswith(displayName,'...'): " + filter), Unrouted = true };
                        }
                        if (m.Success)
                        {
                            var name = m.Groups[1].Value.Replace("''", "'", StringComparison.Ordinal);
                            items = items.Where(o => string.Equals(o["displayName"]?.GetValue<string>(), name, StringComparison.Ordinal));
                        }
                        else
                        {
                            var prefix = starts.Groups[1].Value.Replace("''", "'", StringComparison.Ordinal);
                            items = items.Where(o => (o["displayName"]?.GetValue<string>() ?? string.Empty).StartsWith(prefix, StringComparison.OrdinalIgnoreCase));
                        }
                    }
                    var value = new JsonArray(items.OrderBy(o => o["id"]?.GetValue<string>(), StringComparer.Ordinal).Select(o => (JsonNode)Select(o, query)).ToArray());
                    return Ok(new JsonObject { ["value"] = value });
                case "POST":
                    if (!(Parse(body) is JsonObject created)) return BadRequest("The request body is not a JSON object.");
                    string id;
                    do
                    {
                        // A seeded object may already hold the next fake id; skip it rather than overwrite it.
                        _next++;
                        id = NewIdPrefix + _next.ToString("D12", System.Globalization.CultureInfo.InvariantCulture);
                    }
                    while (_types.Values.Any(t => t.Live.ContainsKey(id) || t.Deleted.ContainsKey(id)));
                    created["id"] = id;
                    var children = new Dictionary<string, List<string>>(StringComparer.Ordinal);
                    foreach (var property in store.Type.Children.Keys) children[property] = new List<string>();
                    store.Children[id] = children;
                    store.Objects[id] = new Dictionary<string, JsonNode>(StringComparer.Ordinal);
                    var response = created.DeepClone();
                    TakeObjectChildren(store, id, created);
                    store.Live[id] = created;
                    return new MtGraphEmulatorResponse { Status = 201, Body = response.ToJsonString() };
                default:
                    return MethodNotAllowed(method, store.Type.Path);
            }
        }

        private MtGraphEmulatorResponse Item(Store store, string method, string id, string query, string body)
        {
            if (!store.Live.TryGetValue(id, out var node)) return NotFound(store.Type.Path + "/" + id);
            switch (method)
            {
                case "GET":
                    return Ok(Select(node, query));
                case "PATCH":
                    if (!Merge(node, body, out var error)) return error;
                    TakeObjectChildren(store, id, node);
                    return NoContent();
                case "PUT":
                    if (!(Parse(body) is JsonObject replacement)) return BadRequest("The request body is not a JSON object.");
                    replacement["id"] = id;
                    if (node.TryGetPropertyValue("@odata.type", out var odataType) && !replacement.ContainsKey("@odata.type")) replacement["@odata.type"] = odataType?.DeepClone();
                    TakeObjectChildren(store, id, replacement);
                    store.Live[id] = replacement;
                    return NoContent();
                case "DELETE":
                    store.Live.Remove(id);
                    store.Deleted[id] = node;
                    return NoContent();
                default:
                    return MethodNotAllowed(method, store.Type.Path + "/" + id);
            }
        }

        private MtGraphEmulatorResponse Child(Store store, string property, string method, string id, string refBody)
        {
            if (!store.Live.ContainsKey(id) || !store.Children.TryGetValue(id, out var children)) return NotFound(store.Type.Path + "/" + id);
            if (!children.TryGetValue(property, out var ids)) children[property] = ids = new List<string>();
            if (refBody == null)
            {
                if (method != "GET") return MethodNotAllowed(method, store.Type.Path + "/" + id + "/" + property);
                var value = new JsonArray(ids.OrderBy(v => v, StringComparer.Ordinal).Select(v => (JsonNode)new JsonObject { ["id"] = v }).ToArray());
                return Ok(new JsonObject { ["value"] = value });
            }
            if (method != "POST") return MethodNotAllowed(method, store.Type.Path + "/" + id + "/" + property + "/$ref");
            var target = (Parse(refBody) as JsonObject)?["@odata.id"]?.GetValue<string>();
            if (string.IsNullOrEmpty(target)) return BadRequest("The reference has no @odata.id.");
            var refId = target.TrimEnd('/').Split('/').Last();
            if (ids.Contains(refId, StringComparer.OrdinalIgnoreCase)) return BadRequest("One or more added object references already exist for the following modified properties: '" + property + "'.");
            ids.Add(refId);
            return NoContent();
        }

        // Moves the object relationships a body carries (settings, assignments) from the object into the store.
        private static void TakeObjectChildren(Store store, string id, JsonObject node)
        {
            if (!store.Objects.TryGetValue(id, out var objects)) store.Objects[id] = objects = new Dictionary<string, JsonNode>(StringComparer.Ordinal);
            foreach (var property in store.Type.ObjectChildren.Keys)
            {
                if (!node.TryGetPropertyValue(property, out var value)) continue;
                node.Remove(property);
                objects[property] = Number(value?.DeepClone());
            }
        }

        // Items of a list get the ids Graph would give them, when the write sent none.
        private static JsonNode Number(JsonNode value)
        {
            if (value is JsonArray array)
            {
                int i = 0;
                foreach (var item in array)
                {
                    if (item is JsonObject o && !o.ContainsKey("id")) o["id"] = i.ToString(System.Globalization.CultureInfo.InvariantCulture);
                    i++;
                }
            }
            return value;
        }

        private MtGraphEmulatorResponse ObjectChild(Store store, string property, string method, string id)
        {
            if (method != "GET") return MethodNotAllowed(method, store.Type.Path + "/" + id + "/" + property);
            if (!store.Objects.TryGetValue(id, out var objects) || !objects.TryGetValue(property, out var value) || value == null)
            {
                return Ok(new JsonObject { ["value"] = new JsonArray() });
            }
            if (value is JsonArray array) return Ok(new JsonObject { ["value"] = array.DeepClone() });
            return Ok(value.DeepClone());
        }

        private MtGraphEmulatorResponse ReplaceCollection(Store store, string property, string bodyProperty, string method, string id, string body)
        {
            if (method != "POST" && method != "PUT" && method != "PATCH") return MethodNotAllowed(method, store.Type.Path + "/" + id);
            if (!(Parse(body) is JsonObject request) || !(request[bodyProperty] is JsonArray list)) return BadRequest("The request body has no " + bodyProperty + " array.");
            if (!store.Type.ObjectChildren.ContainsKey(property))
            {
                // A list Graph returns inline (read with $expand, such as a compliance policy's scheduled actions).
                store.Live[id][property] = Number(list.DeepClone());
                return NoContent();
            }
            if (!store.Objects.TryGetValue(id, out var objects)) store.Objects[id] = objects = new Dictionary<string, JsonNode>(StringComparer.Ordinal);
            objects[property] = Number(list.DeepClone());
            return NoContent();
        }

        private MtGraphEmulatorResponse RemoveChild(Store store, string property, string method, string id, string refId)
        {
            if (method != "DELETE") return MethodNotAllowed(method, store.Type.Path + "/" + id + "/" + property + "/" + refId + "/$ref");
            if (!store.Children.TryGetValue(id, out var children) || !children.TryGetValue(property, out var ids)) return NotFound(store.Type.Path + "/" + id + "/" + property + "/" + refId);
            int removed = ids.RemoveAll(v => string.Equals(v, refId, StringComparison.OrdinalIgnoreCase));
            return removed > 0 ? NoContent() : NotFound(store.Type.Path + "/" + id + "/" + property + "/" + refId);
        }

        private MtGraphEmulatorResponse Restore(Store store, string method, string id)
        {
            if (method != "POST") return MethodNotAllowed(method, store.Type.RestorePath);
            var node = store.Deleted[id];
            store.Deleted.Remove(id);
            store.Live[id] = node;
            return Ok(node);
        }

        private static bool Merge(JsonObject target, string body, out MtGraphEmulatorResponse error)
        {
            error = null;
            if (!(Parse(body) is JsonObject patch))
            {
                error = BadRequest("The request body is not a JSON object.");
                return false;
            }
            foreach (var pair in patch.ToList())
            {
                if (pair.Key == "id") continue;
                target[pair.Key] = pair.Value?.DeepClone();
            }
            return true;
        }

        private static JsonObject Select(JsonObject node, string query)
        {
            var copy = (JsonObject)node.DeepClone();
            var select = QueryValue(query, "$select");
            if (string.IsNullOrEmpty(select)) return copy;
            var keep = new HashSet<string>(select.Split(',').Select(s => s.Trim()), StringComparer.OrdinalIgnoreCase) { "id", "@odata.type" };
            foreach (var key in copy.Select(p => p.Key).ToList())
            {
                if (!keep.Contains(key)) copy.Remove(key);
            }
            return copy;
        }

        private Store StoreOf(string type)
        {
            if (type == null || !_types.TryGetValue(type, out var store)) throw new ArgumentException("The emulated tenant has no type " + type + ".");
            return store;
        }

        private static (string Path, string Query) Split(string uri)
        {
            var text = uri ?? string.Empty;
            if (Uri.TryCreate(text, UriKind.Absolute, out var absolute) && (absolute.Scheme == Uri.UriSchemeHttps || absolute.Scheme == Uri.UriSchemeHttp))
            {
                text = absolute.PathAndQuery;
            }
            string query = string.Empty;
            int q = text.IndexOf('?');
            if (q >= 0)
            {
                query = text.Substring(q + 1);
                text = text.Substring(0, q);
            }
            text = "/" + text.Trim('/');
            text = Regex.Replace(text, @"^/(beta|v1\.0)(?=/|$)", string.Empty, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
            if (text.Length == 0) text = "/";
            return (text, query);
        }

        private static string QueryValue(string query, string name)
        {
            foreach (var part in (query ?? string.Empty).Split('&'))
            {
                int eq = part.IndexOf('=');
                if (eq <= 0) continue;
                if (string.Equals(Uri.UnescapeDataString(part.Substring(0, eq)), name, StringComparison.OrdinalIgnoreCase))
                {
                    return Uri.UnescapeDataString(part.Substring(eq + 1).Replace('+', ' '));
                }
            }
            return null;
        }

        private static bool Same(string path, string template) => string.Equals(path.TrimEnd('/'), "/" + (template ?? string.Empty).Trim('/'), StringComparison.OrdinalIgnoreCase);

        private static bool Match(string template, string[] segments, out string id)
        {
            id = null;
            if (string.IsNullOrEmpty(template)) return false;
            var parts = ("/" + template.Trim('/')).Split('/');
            if (parts.Length != segments.Length) return false;
            for (int i = 0; i < parts.Length; i++)
            {
                if (parts[i] == "{id}")
                {
                    if (segments[i].Length == 0) return false;
                    id = Uri.UnescapeDataString(segments[i]);
                    continue;
                }
                if (!string.Equals(parts[i], segments[i], StringComparison.OrdinalIgnoreCase)) return false;
            }
            return id != null;
        }

        private static bool MatchRef(string template, string[] segments, out string id, out string refId)
        {
            refId = null;
            var parts = ("/" + template.Trim('/')).Split('/');
            int at = Array.IndexOf(parts, "{ref}");
            if (at < 0 || parts.Length != segments.Length || segments[at].Length == 0 || segments[at] == "$ref")
            {
                id = null;
                return false;
            }
            var copy = (string[])segments.Clone();
            refId = Uri.UnescapeDataString(segments[at]);
            copy[at] = "{ref}";
            return Match(template, copy, out id);
        }

        private static JsonNode Parse(string body)
        {
            if (string.IsNullOrWhiteSpace(body)) return null;
            try { return JsonNode.Parse(body); }
            catch (System.Text.Json.JsonException) { return null; }
        }

        // A cmdlet run: Get- reads one (by -Identity, which also matches the name) or all, Set- merges its parameters into
        // the object, New- adds one keyed by its name, Remove- deletes. The answer is a page as InvokeCommand sends it.
        private MtGraphEmulatorResponse Cmdlet(string path, string body)
        {
            var m = Regex.Match(path, @"^/(?<endpoint>[a-z]+)/(?<verb>[A-Za-z]+)-(?<noun>[A-Za-z0-9]+)$", RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
            var store = m.Success ? _types.Values.FirstOrDefault(s => s.Type.CmdletNoun != null &&
                string.Equals(s.Type.CmdletNoun, m.Groups["noun"].Value, StringComparison.OrdinalIgnoreCase) &&
                string.Equals(s.Type.Endpoint, m.Groups["endpoint"].Value, StringComparison.OrdinalIgnoreCase)) : null;
            if (store == null)
            {
                return new MtGraphEmulatorResponse { Status = 404, Body = Error("MaesterEmulatorNoRoute", "The emulated tenant has no cmdlet type for " + path + ". Seed the type in the scenario, or add it to the emulator."), Unrouted = true };
            }
            JsonObject parameters;
            try { parameters = string.IsNullOrEmpty(body) ? new JsonObject() : JsonNode.Parse(body) as JsonObject; }
            catch (System.Text.Json.JsonException) { parameters = null; }
            if (parameters == null) return new MtGraphEmulatorResponse { Status = 400, Body = Error("BadRequest", "The parameters are not a JSON object.") };
            string verb = m.Groups["verb"].Value.ToUpperInvariant();
            if (store.Type.Singleton)
            {
                // One object per tenant (SharePoint tenant settings): Get- reads it and Set- changes it, with no identity.
                if (store.Singleton == null) return NotFound(path);
                switch (verb)
                {
                    case "GET": return Ok(new JsonObject { ["value"] = new JsonArray(store.Singleton.DeepClone()) });
                    case "SET":
                        foreach (var p in parameters) store.Singleton[p.Key] = p.Value?.DeepClone();
                        return NoContent();
                    default: return MethodNotAllowed("CMDLET " + verb, path);
                }
            }
            // A read names the object with -Identity; a write with the recipe's identity parameter (a SharePoint theme's -Name).
            string identity = parameters[store.Type.IdentityParameter ?? "Identity"] is JsonValue iv && iv.TryGetValue(out string ivs) ? ivs
                : verb == "GET" && parameters["Identity"] is JsonValue gv && gv.TryGetValue(out string gvs) ? gvs : null;
            string found = identity == null ? null : FindCmdletKey(store, identity);
            switch (verb)
            {
                case "GET":
                    if (identity == null) return Ok(new JsonObject { ["value"] = new JsonArray(store.Live.Values.Select(v => (JsonNode)v.DeepClone()).ToArray()) });
                    if (found == null) return CmdletNotFound(identity);
                    return Ok(new JsonObject { ["value"] = new JsonArray(store.Live[found].DeepClone()) });
                case "SET":
                    if (found == null) return CmdletNotFound(identity ?? "(no identity)");
                    foreach (var p in parameters)
                    {
                        if (string.Equals(p.Key, store.Type.IdentityParameter ?? "Identity", StringComparison.Ordinal)) continue;
                        store.Live[found][p.Key] = p.Value?.DeepClone();
                    }
                    return NoContent();
                case "NEW":
                    string name = parameters[store.Type.NameProperty] is JsonValue nv && nv.TryGetValue(out string nvs) ? nvs : null;
                    if (string.IsNullOrEmpty(name)) return new MtGraphEmulatorResponse { Status = 400, Body = Error("ParameterBindingException", "A parameter cannot be found: " + store.Type.NameProperty + " is required.") };
                    if (FindCmdletKey(store, name) != null) return new MtGraphEmulatorResponse { Status = 400, Body = Error("ManagementObjectAlreadyExistsException", "An object named " + name + " already exists.") };
                    var created = (JsonObject)parameters.DeepClone();
                    // An Exchange rule is created on or off with -Enabled, and read back as State.
                    var st = store.Type.State;
                    if (st != null && !string.IsNullOrEmpty(st.CreateParameter) &&
                        created.TryGetPropertyValue(st.CreateParameter, out JsonNode en) && en is JsonValue env && env.TryGetValue(out bool enabled))
                    {
                        created.Remove(st.CreateParameter);
                        created[st.Property] = enabled ? st.Enabled : st.Disabled;
                    }
                    created[store.Type.KeyProperty] = name;
                    created["Guid"] = NewIdPrefix + (++_next).ToString("D12", System.Globalization.CultureInfo.InvariantCulture);
                    store.Live[name] = created;
                    return Ok(new JsonObject { ["value"] = new JsonArray(created.DeepClone()) });
                case "ENABLE":
                case "DISABLE":
                    if (store.Type.State == null) return MethodNotAllowed("CMDLET " + verb, path);
                    if (found == null) return CmdletNotFound(identity ?? "(no identity)");
                    store.Live[found][store.Type.State.Property] = verb == "ENABLE" ? store.Type.State.Enabled : store.Type.State.Disabled;
                    return NoContent();
                case "REMOVE":
                    if (found == null) return CmdletNotFound(identity ?? "(no identity)");
                    store.Live.Remove(found);
                    return NoContent();
                default:
                    return MethodNotAllowed("CMDLET " + verb, path);
            }
        }

        private static string FindCmdletKey(Store store, string identity)
        {
            if (store.Live.ContainsKey(identity)) return store.Live.Keys.First(k => string.Equals(k, identity, StringComparison.OrdinalIgnoreCase));
            // A Teams policy reads as Tag:Sales and is named Sales in a write.
            if (store.Live.ContainsKey("Tag:" + identity)) return store.Live.Keys.First(k => string.Equals(k, "Tag:" + identity, StringComparison.OrdinalIgnoreCase));
            foreach (var p in store.Live)
            {
                if (p.Value[store.Type.NameProperty] is JsonValue v && v.TryGetValue(out string n) && string.Equals(n, identity, StringComparison.OrdinalIgnoreCase)) return p.Key;
                if (p.Value["Guid"] is JsonValue g && g.TryGetValue(out string gs) && string.Equals(gs, identity, StringComparison.OrdinalIgnoreCase)) return p.Key;
            }
            return null;
        }

        private static MtGraphEmulatorResponse CmdletNotFound(string identity) =>
            new MtGraphEmulatorResponse { Status = 404, Body = Error("ManagementObjectNotFoundException", "The operation couldn't be performed because object '" + identity + "' couldn't be found.") };

        private static string Error(string code, string message) => new JsonObject { ["error"] = new JsonObject { ["code"] = code, ["message"] = message } }.ToJsonString();

        private static MtGraphEmulatorResponse Ok(JsonNode node) => new MtGraphEmulatorResponse { Status = 200, Body = node.ToJsonString() };

        private static MtGraphEmulatorResponse NoContent() => new MtGraphEmulatorResponse { Status = 204 };

        private static MtGraphEmulatorResponse NotFound(string path) => new MtGraphEmulatorResponse { Status = 404, Body = Error("Request_ResourceNotFound", "Resource '" + path + "' does not exist or one of its queried reference-property objects are not present.") };

        private static MtGraphEmulatorResponse BadRequest(string message) => new MtGraphEmulatorResponse { Status = 400, Body = Error("Request_BadRequest", message) };

        private static MtGraphEmulatorResponse MethodNotAllowed(string method, string path) => new MtGraphEmulatorResponse { Status = 405, Body = Error("MethodNotAllowed", method + " is not allowed on " + path + ".") };
    }
}
