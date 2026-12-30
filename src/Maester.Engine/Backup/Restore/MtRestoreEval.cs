using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Maester.Engine.Backup.Restore
{
    /// <summary>
    /// How Invoke-MtRestoreEval tests a recipe live (evals L1 to L5): the object it creates in a test tenant, the change
    /// it makes before restoring it, the child it attaches, and the values the object may never hold. The eval only ever
    /// writes to objects it created, named <c>MaesterRestoreEval-&lt;type&gt;-&lt;run&gt;</c>.
    /// </summary>
    public sealed class MtRestoreEval
    {
        /// <summary>Every object an eval creates has a display name starting with this.</summary>
        public const string Prefix = "MaesterRestoreEval-";

        /// <summary>
        /// The body of the test object. String values may hold <c>{name}</c> (the display name) and <c>{nickname}</c>
        /// (the same, letters and digits only, for properties such as <c>mailNickname</c>).
        /// </summary>
        public JsonObject Create { get; set; }

        /// <summary>The PATCH body the eval sends after the backup, so the restore has a property to put back (L1).</summary>
        public JsonObject Change { get; set; }

        /// <summary>
        /// A child property of the recipe (such as <c>members</c>). Before the backup the eval adds one user to it, and
        /// later removes the user, so the restore has a child to add back (L4). Empty when the type has no children.
        /// </summary>
        public string Child { get; set; }

        /// <summary>
        /// The path that deletes the object from the recycle bin for good (such as <c>/directory/deletedItems/{id}</c>),
        /// so the eval can test a recreate (L2) and leave nothing behind (L5). Empty when deleted objects are not kept.
        /// </summary>
        public string PurgePath { get; set; }

        /// <summary>
        /// The property that names an object (<c>displayName</c>, or <c>name</c> for a settings catalog policy): the test
        /// object's name goes here, and the eval finds and removes only objects whose name starts with the prefix.
        /// </summary>
        public string NameProperty { get; set; } = "displayName";

        /// <summary>
        /// A relationship written as a whole list (a recipe collection, such as an Intune policy's assignments) that the
        /// eval sets, clears and restores. The item may hold <c>{group}</c>: the eval creates an empty security group for it.
        /// </summary>
        public MtRestoreEvalCollection Collection { get; set; }

        /// <summary>
        /// The catalogue type of an object the test object belongs to (an Exchange rule's policy). The eval first creates a
        /// test object of that type with its own recipe's eval, and <c>{parent}</c> in the create and change bodies becomes
        /// its key (its name, for a cmdlet type). It is removed after the test object.
        /// </summary>
        public string Parent { get; set; }

        /// <summary>
        /// Values the test object must never hold, such as a Conditional Access policy's <c>state</c> of
        /// <c>enabled</c>. The recipe is refused when its create or change body holds one, and the eval refuses to send
        /// any request whose body holds one.
        /// </summary>
        public MtRestoreBlockWhen[] Never { get; set; } = Array.Empty<MtRestoreBlockWhen>();

        /// <summary>The display name of the test object of a type in a run.</summary>
        public static string NameFor(string type, string runId) => NameFor(type, runId, 0);

        /// <summary>
        /// The test object's name, at most <paramref name="maxLength"/> characters (0: no limit): the type's leaf is
        /// shortened when needed, never the prefix or the run id, which clean-up reads.
        /// </summary>
        public static string NameFor(string type, string runId, int maxLength)
        {
            string leaf = (type ?? string.Empty).Split('/').Last();
            string name = Prefix + leaf + "-" + runId;
            if (maxLength <= 0 || name.Length <= maxLength) return name;
            int keep = maxLength - Prefix.Length - 1 - (runId ?? string.Empty).Length;
            if (keep < 1) throw new ArgumentException("A name of " + maxLength + " characters cannot hold the prefix and the run id.", nameof(maxLength));
            // Two leaves that start alike (hosted-content-filter-policy and -rule) must not shorten to the same name: the
            // shortened leaf ends with a few characters of a hash of the whole leaf.
            if (keep < 6) return Prefix + leaf.Substring(0, keep).TrimEnd('-') + "-" + runId;
            uint h = 2166136261;
            foreach (char ch in leaf) { h ^= ch; h *= 16777619; }
            string tag = (h % 0x10000).ToString("x4", System.Globalization.CultureInfo.InvariantCulture);
            return Prefix + leaf.Substring(0, keep - 5).TrimEnd('-') + "-" + tag + "-" + runId;
        }

        /// <summary>The most characters the test object's name may have (0: no limit), for services with short names.</summary>
        public int NameLength { get; set; }

        /// <summary>The create body for a display name.</summary>
        public string RenderCreate(string name) => Render(Create, name);

        /// <summary>The change body.</summary>
        public string RenderChange(string name) => Render(Change, name);

        /// <summary>The reasons the JSON object breaks a rule in <see cref="Never"/>, or none.</summary>
        public string[] Violations(string json)
        {
            if (string.IsNullOrWhiteSpace(json) || Never == null || Never.Length == 0) return Array.Empty<string>();
            JsonNode node;
            try
            {
                node = JsonNode.Parse(json);
            }
            catch (System.Text.Json.JsonException)
            {
                return Array.Empty<string>();
            }
            var reasons = new List<string>();
            foreach (var rule in Never)
            {
                JsonNode value = node;
                foreach (string part in rule.Property.Split('.'))
                {
                    value = value is JsonObject o && o.TryGetPropertyValue(part, out var next) ? next : null;
                    if (value == null) break;
                }
                if (value is JsonValue v && v.TryGetValue<string>(out string s) && string.Equals(s, rule.Value, StringComparison.OrdinalIgnoreCase))
                {
                    reasons.Add(rule.Property + " = " + rule.Value + ": " + rule.Reason);
                }
                else if (value is JsonValue b && b.TryGetValue<bool>(out bool flag) && string.Equals(flag ? "true" : "false", rule.Value, StringComparison.OrdinalIgnoreCase))
                {
                    reasons.Add(rule.Property + " = " + rule.Value + ": " + rule.Reason);
                }
            }
            return reasons.ToArray();
        }

        internal void Validate(MtRestoreRecipe recipe)
        {
            string type = recipe.Type;
            if (recipe.Singleton) throw new FormatException(type + ": a singleton has no live eval, as the eval only writes to objects it creates.");
            if (!recipe.Supports("create")) throw new FormatException(type + ": eval needs the create operation, to make its own test object.");
            if (Create == null || Create.Count == 0) throw new FormatException(type + ": eval.create is empty.");
            if (string.IsNullOrWhiteSpace(NameProperty)) NameProperty = "displayName";
            string displayName = Create.TryGetPropertyValue(NameProperty, out var dn) && dn is JsonValue dv && dv.TryGetValue<string>(out string d) ? d : null;
            if (displayName == null || !displayName.StartsWith("{name}", StringComparison.Ordinal))
            {
                throw new FormatException(type + ": eval.create." + NameProperty + " must start with {name}, so the eval can find and remove its own objects.");
            }
            if (Change == null || Change.Count == 0) throw new FormatException(type + ": eval.change is empty.");
            if (!string.IsNullOrWhiteSpace(Parent) && (Parent.IndexOf('/') <= 0 || string.Equals(Parent, type, StringComparison.Ordinal)))
            {
                throw new FormatException(type + ": eval.parent must name another catalogue type, such as exchange/hosted-content-filter-policy.");
            }
            if (Change.TryGetPropertyValue(NameProperty, out var cn) &&
                !(cn is JsonValue cv && cv.TryGetValue<string>(out string changed) && changed.StartsWith("{name}", StringComparison.Ordinal)))
            {
                throw new FormatException(type + ": eval.change." + NameProperty + " must start with {name}, so the eval can still remove the object if the restore fails.");
            }
            if (Collection != null)
            {
                if (string.IsNullOrWhiteSpace(Collection.Property) || !recipe.Collections.Any(c => string.Equals(c.Property, Collection.Property, StringComparison.Ordinal)))
                {
                    throw new FormatException(type + ": eval.collection.property must name one of the recipe's collections.");
                }
                if (Collection.Item == null || Collection.Item.Count == 0) throw new FormatException(type + ": eval.collection.item is empty.");
            }
            foreach (var rule in Never ?? Array.Empty<MtRestoreBlockWhen>())
            {
                if (rule == null || string.IsNullOrWhiteSpace(rule.Property) || string.IsNullOrWhiteSpace(rule.Value) || string.IsNullOrWhiteSpace(rule.Reason))
                {
                    throw new FormatException(type + ": every eval.never needs property, value and reason.");
                }
            }
            foreach (string body in new[] { RenderCreate("x"), RenderChange("x") })
            {
                var broken = Violations(body);
                if (broken.Length > 0) throw new FormatException(type + ": eval body breaks its own rule: " + broken[0]);
            }
            if (!string.IsNullOrEmpty(Child) && !recipe.Children.Any(c => string.Equals(c.Property, Child, StringComparison.Ordinal)))
            {
                throw new FormatException(type + ": eval.child '" + Child + "' is not one of the recipe's children.");
            }
            if (!string.IsNullOrEmpty(PurgePath) && (!PurgePath.StartsWith("/", StringComparison.Ordinal) || PurgePath.IndexOf("{id}", StringComparison.Ordinal) < 0))
            {
                throw new FormatException(type + ": eval.purgePath must start with / and hold {id}.");
            }
        }

        private static string Render(JsonObject template, string name)
        {
            if (template == null) return null;
            string nickname = Regex.Replace(name ?? string.Empty, "[^A-Za-z0-9]", string.Empty, RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
            var copy = template.DeepClone();
            Replace(copy, name ?? string.Empty, nickname);
            return copy.ToJsonString();
        }

        private static void Replace(JsonNode node, string name, string nickname)
        {
            if (node is JsonObject o)
            {
                foreach (var key in o.Select(p => p.Key).ToList())
                {
                    var child = o[key];
                    if (child is JsonValue v && v.TryGetValue<string>(out string s)) o[key] = s.Replace("{name}", name, StringComparison.Ordinal).Replace("{nickname}", nickname, StringComparison.Ordinal);
                    else Replace(child, name, nickname);
                }
            }
            else if (node is JsonArray a)
            {
                for (int i = 0; i < a.Count; i++)
                {
                    if (a[i] is JsonValue v && v.TryGetValue<string>(out string s)) a[i] = s.Replace("{name}", name, StringComparison.Ordinal).Replace("{nickname}", nickname, StringComparison.Ordinal);
                    else Replace(a[i], name, nickname);
                }
            }
        }
    }

    /// <summary>
    /// Turns what a live eval saw in a test tenant into mock data that can be committed: every id becomes a fake one
    /// starting <c>fa4efa4e</c>, the tenant's domains become <c>contoso.example</c>, and the names of the test objects and
    /// the people in them become Contoso ones. <see cref="Leftovers"/> lists anything that still looks real, and the
    /// eval refuses to write a scenario that has some.
    /// </summary>
    /// <summary>The list an eval writes to a recipe collection: one item, which may hold <c>{group}</c>.</summary>
    public sealed class MtRestoreEvalCollection
    {
        /// <summary>The recipe collection's property, such as <c>assignments</c>.</summary>
        public string Property { get; set; }

        /// <summary>The one item the eval writes, such as an assignment to <c>{group}</c>.</summary>
        public JsonObject Item { get; set; }

        /// <summary>The item with <c>{group}</c> replaced by the id of the eval's test group.</summary>
        public string RenderItem(string groupId)
        {
            var copy = Item?.DeepClone();
            ReplaceGroup(copy, groupId ?? string.Empty);
            return copy?.ToJsonString();
        }

        private static void ReplaceGroup(JsonNode node, string groupId)
        {
            if (node is JsonObject o)
            {
                foreach (var key in o.Select(p => p.Key).ToList())
                {
                    if (o[key] is JsonValue v && v.TryGetValue<string>(out string s)) o[key] = s.Replace("{group}", groupId, StringComparison.Ordinal);
                    else ReplaceGroup(o[key], groupId);
                }
            }
            else if (node is JsonArray a)
            {
                foreach (var item in a) ReplaceGroup(item, groupId);
            }
        }
    }

    public sealed class MtRestoreEvalSanitizer
    {
        /// <summary>The fake tenant id of every generated scenario.</summary>
        public const string FakeTenantId = "fa4efa4e-0000-4000-8000-000000000000";

        private static readonly Regex Guid = new Regex("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));

        // A security identifier: a group's or user's (S-1-12-1-...) holds its object id, an on-premises one (S-1-5-21-...)
        // the domain's.
        private static readonly Regex Sid = new Regex(@"S-1-(?:12-1|5-21)(?:-\d+){3,5}", RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
        private const string FakeSidPrefix = "S-1-12-1-1000-1000-1000-";

        private readonly Dictionary<string, string> _ids = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        // An email address or user principal name in a domain that is not already a fake one, and a tenant's initial
        // domain: caught even when the tenant's domains could not be read.
        private static readonly Regex Email = new Regex(@"(?<![A-Za-z0-9._%+\\-])[A-Za-z0-9._%+-]+@(?!o?data\.[A-Za-z]+(?![A-Za-z0-9.-]))(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}(?![A-Za-z0-9.-])", RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
        // The domain of an address whose local part the email pattern did not take, such as one with a JSON escape in it.
        private static readonly Regex AtDomain = new Regex(@"(?<=[A-Za-z0-9._%+-])@(?!o?data\.[A-Za-z]+(?![A-Za-z0-9.-]))((?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,})(?![A-Za-z0-9.-])", RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
        private static readonly Regex InitialDomain = new Regex(@"(?<![A-Za-z0-9-])[A-Za-z0-9-]+\.onmicrosoft\.com(?![A-Za-z0-9-])", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
        // Exchange Online names the servers and directory forest that hold the tenant (NAMP123A004.PROD.OUTLOOK.COM) in
        // DistinguishedName, OrganizationId and OriginatingServer: they say where the tenant lives, so they are replaced.
        private static readonly Regex ExoHost = new Regex(@"(?<![A-Za-z0-9-])(?:[A-Za-z0-9-]+\.)+prod\.outlook\.com(?![A-Za-z0-9-])", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
        private static readonly Regex ExoForestDn = new Regex(@"DC=[A-Za-z0-9-]+,DC=PROD,DC=OUTLOOK,DC=COM", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
        private const string FakeExoHost = "SERVER01.PROD.OUTLOOK.EXAMPLE";
        // A Teams policy's ConfigId is an opaque value the service derives for the tenant's policy.
        private static readonly Regex TeamsConfigId = new Regex(@"(""ConfigId""\s*:\s*"")[^""]*("")", RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
        private readonly Dictionary<string, string> _emails = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, string> _sids = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        private readonly List<KeyValuePair<string, string>> _text = new List<KeyValuePair<string, string>>();
        private readonly List<string> _domains = new List<string>();
        private readonly List<string> _mappedKeys = new List<string>();
        private const string ZeroGuid = "00000000-0000-0000-0000-000000000000";
        private int _next;

        private static bool IsGuid(string value) => value.Length == 36 && Guid.IsMatch(value);

        /// <summary>Starts a sanitizer for a tenant and its domains (verified and onmicrosoft.com).</summary>
        public MtRestoreEvalSanitizer(string tenantId, string[] domains)
        {
            if (!string.IsNullOrEmpty(tenantId)) _ids[tenantId] = FakeTenantId;
            foreach (string d in domains ?? Array.Empty<string>())
            {
                if (!string.IsNullOrWhiteSpace(d)) _domains.Add(d.Trim());
            }
            _domains.Sort((a, b) => b.Length.CompareTo(a.Length));
        }

        /// <summary>Maps an id to a chosen fake one (such as the id the emulator gives an object it creates).</summary>
        public void MapId(string realId, string fakeId)
        {
            if (string.IsNullOrEmpty(realId) || string.IsNullOrEmpty(fakeId)) return;
            if (!fakeId.StartsWith("fa4efa4e", StringComparison.OrdinalIgnoreCase)) throw new ArgumentException("A fake id must start with fa4efa4e.", nameof(fakeId));
            _ids[realId] = fakeId;
            if (!IsGuid(realId)) _mappedKeys.Add(realId);
        }

        /// <summary>The fake id of a real one, given the next free fake id the first time it is seen.</summary>
        public string IdFor(string realId)
        {
            if (string.IsNullOrEmpty(realId)) return realId;
            if (_ids.TryGetValue(realId, out string mapped)) return mapped;
            if (realId.StartsWith("fa4efa4e", StringComparison.OrdinalIgnoreCase)) return realId;
            // An id that is not a GUID keeps its shape, so it still matches the paths and bodies it appears in: the GUIDs in
            // it, and any domain, address or mapped text, are replaced (T_<guid> becomes T_<fake>); a number, such as a role
            // scope tag's, is kept.
            if (!IsGuid(realId)) return Sanitize(realId);
            if (!_ids.TryGetValue(realId, out string fake))
            {
                _next++;
                fake = "fa4efa4e-0000-4000-8000-" + (0x100 + _next).ToString("x12", System.Globalization.CultureInfo.InvariantCulture);
                _ids[realId] = fake;
            }
            return fake;
        }

        /// <summary>Replaces a piece of text (such as a test object's real display name) wherever it appears.</summary>
        public void MapText(string real, string fake)
        {
            if (string.IsNullOrEmpty(real)) return;
            _text.RemoveAll(p => string.Equals(p.Key, real, StringComparison.Ordinal));
            _text.Add(new KeyValuePair<string, string>(real, fake ?? string.Empty));
            _text.Sort((a, b) => b.Key.Length.CompareTo(a.Key.Length));
        }

        /// <summary>A copy with the same mappings, for one scenario's own extra ones.</summary>
        public MtRestoreEvalSanitizer Copy()
        {
            var copy = new MtRestoreEvalSanitizer(null, _domains.ToArray());
            foreach (var p in _ids) copy._ids[p.Key] = p.Value;
            copy._mappedKeys.AddRange(_mappedKeys);
            foreach (var p in _sids) copy._sids[p.Key] = p.Value;
            foreach (var p in _emails) copy._emails[p.Key] = p.Value;
            copy._text.AddRange(_text);
            copy._next = _next;
            return copy;
        }

        /// <summary>The text with every id, mapped text and domain replaced.</summary>
        public string Sanitize(string text)
        {
            if (string.IsNullOrEmpty(text)) return text;
            string result = text;
            foreach (var p in _text) result = result.Replace(p.Key, p.Value, StringComparison.OrdinalIgnoreCase);
            // An id that is not a GUID and was mapped to a chosen one (an object the restore created): replaced where it
            // stands as a whole path segment or a whole JSON string, before its GUIDs are.
            foreach (string k in _mappedKeys.OrderByDescending(k => k.Length))
            {
                string esc = Regex.Escape(k);
                result = Regex.Replace(result, "(?<=/)" + esc + "(?=[/?\"]|$)|(?<=\")" + esc + "(?=\")", _ids[k], RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
            }
            result = Guid.Replace(result, m => m.Value == ZeroGuid ? m.Value : IdFor(m.Value));
            result = Sid.Replace(result, m =>
            {
                if (m.Value.StartsWith(FakeSidPrefix, StringComparison.Ordinal)) return m.Value;
                if (!_sids.TryGetValue(m.Value, out string fake))
                {
                    fake = FakeSidPrefix + (_sids.Count + 1).ToString(System.Globalization.CultureInfo.InvariantCulture);
                    _sids[m.Value] = fake;
                }
                return fake;
            });
            foreach (string d in _domains)
            {
                string fake = d.EndsWith(".onmicrosoft.com", StringComparison.OrdinalIgnoreCase) ? "contoso.onmicrosoft.example" : "contoso.example";
                result = Regex.Replace(result, "(?<![A-Za-z0-9-])" + Regex.Escape(d) + "(?![A-Za-z0-9-])", fake, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
            }
            result = InitialDomain.Replace(result, "contoso.onmicrosoft.example");
            result = ExoForestDn.Replace(result, "DC=SERVER01,DC=PROD,DC=OUTLOOK,DC=EXAMPLE");
            result = ExoHost.Replace(result, FakeExoHost);
            result = TeamsConfigId.Replace(result, "${1}fa4efa4eConfigId${2}");
            result = Email.Replace(result, m =>
            {
                if (IsFakeAddress(m.Value)) return m.Value;
                if (!_emails.TryGetValue(m.Value, out string fake))
                {
                    fake = "user" + (_emails.Count + 1).ToString(System.Globalization.CultureInfo.InvariantCulture) + "@contoso.example";
                    _emails[m.Value] = fake;
                }
                return fake;
            });
            result = AtDomain.Replace(result, m => IsFakeAddress(m.Value) ? m.Value : "@contoso.example");
            return result;
        }

        private static bool IsFakeAddress(string address)
        {
            int at = address.LastIndexOf('@');
            string domain = at < 0 ? address : address.Substring(at + 1);
            return domain.EndsWith(".example", StringComparison.OrdinalIgnoreCase) || string.Equals(domain, "example", StringComparison.OrdinalIgnoreCase);
        }

        /// <summary>
        /// What in the text still looks real: an id that does not start <c>fa4efa4e</c> (other than the all-zero id), a
        /// security identifier, a domain of the tenant, an initial (onmicrosoft.com) domain, an email address outside a fake
        /// .example domain, or a mapped piece of text.
        /// </summary>
        public string[] Leftovers(string text)
        {
            if (string.IsNullOrEmpty(text)) return Array.Empty<string>();
            var found = new SortedSet<string>(StringComparer.Ordinal);
            foreach (Match m in Guid.Matches(text))
            {
                if (!m.Value.StartsWith("fa4efa4e", StringComparison.OrdinalIgnoreCase) && m.Value != ZeroGuid) found.Add(m.Value);
            }
            foreach (Match m in Sid.Matches(text))
            {
                if (!m.Value.StartsWith(FakeSidPrefix, StringComparison.Ordinal)) found.Add(m.Value);
            }
            foreach (string d in _domains)
            {
                if (text.IndexOf(d, StringComparison.OrdinalIgnoreCase) >= 0) found.Add(d);
            }
            foreach (Match m in InitialDomain.Matches(text)) found.Add(m.Value);
            foreach (Match m in ExoHost.Matches(text)) found.Add(m.Value);
            foreach (Match m in ExoForestDn.Matches(text)) found.Add(m.Value);
            foreach (Match m in Email.Matches(text))
            {
                if (!IsFakeAddress(m.Value)) found.Add(m.Value);
            }
            foreach (Match m in AtDomain.Matches(text))
            {
                if (!IsFakeAddress(m.Value)) found.Add(m.Groups[1].Value);
            }
            foreach (var p in _text)
            {
                if (text.IndexOf(p.Key, StringComparison.OrdinalIgnoreCase) >= 0) found.Add(p.Key);
            }
            return found.ToArray();
        }
    }
}
