using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;

namespace Maester.Engine.Backup.Restore
{
    /// <summary>A property of a type that holds the key of an object of another type.</summary>
    public sealed class MtRestoreDependency
    {
        /// <summary>JSON path of the value: <c>$.a.b</c> for one value, <c>$.a.b[*]</c> for each value of an array.</summary>
        public string Path { get; set; }

        /// <summary>The catalogue type of the object the value names, such as <c>entra/named-location-policy</c>.</summary>
        public string Type { get; set; }

        /// <summary>Values that are not keys (such as <c>All</c> or <c>AllTrusted</c>), compared case-insensitively.</summary>
        public string[] Ignore { get; set; } = Array.Empty<string>();

        /// <summary>
        /// True when the value may be missing from the tenant without blocking the restore: the step goes ahead and the
        /// plan lists the missing object as a warning. Used for links Graph accepts to a missing object.
        /// </summary>
        public bool Optional { get; set; }
    }

    /// <summary>A property value that means objects of the type cannot be restored (a group synced from on-premises AD).</summary>
    public sealed class MtRestoreBlockWhen
    {
        /// <summary>Top-level property of the backed-up or live object.</summary>
        public string Property { get; set; }

        /// <summary>The value, as JSON text (<c>true</c>, <c>"Unified"</c>).</summary>
        public string Value { get; set; }

        /// <summary>The sentence the blocked step shows.</summary>
        public string Reason { get; set; }
    }

    /// <summary>How an object the tenant has and the backup does not is removed (with -RemoveAdded).</summary>
    public sealed class MtRestoreRemove
    {
        /// <summary>The DELETE path, with <c>{id}</c> for the object's key.</summary>
        public string Path { get; set; }

        /// <summary>A property that names who an object grants access to (a role assignment's <c>principalId</c>): an
        /// object that names the identity the restore runs as is never removed, so the restore cannot lock out the
        /// person or app running it.</summary>
        public string KeepCaller { get; set; }

        /// <summary>Kinds of object the tenant must keep at least one of (the last Global Administrator): a removal that
        /// would leave none is not made.</summary>
        public List<MtRestoreKeepLast> KeepLast { get; set; } = new List<MtRestoreKeepLast>();
    }

    /// <summary>A kind of object the tenant always keeps one of: every listed property has the listed text value.</summary>
    public sealed class MtRestoreKeepLast
    {
        /// <summary>What the objects are, for messages ("Global Administrator").</summary>
        public string Label { get; set; }

        /// <summary>Property name to the text value it must have.</summary>
        public Dictionary<string, string> Where { get; set; } = new Dictionary<string, string>();

        /// <summary>Whether a live object is of this kind.</summary>
        public bool Matches(System.Text.Json.Nodes.JsonObject o)
        {
            if (o == null || Where == null || Where.Count == 0) return false;
            foreach (var pair in Where)
            {
                if (!(o[pair.Key] is System.Text.Json.Nodes.JsonValue v) || !v.TryGetValue(out string have) ||
                    !string.Equals(have, pair.Value, StringComparison.OrdinalIgnoreCase)) return false;
            }
            return true;
        }
    }

    /// <summary>How a deleted object of a type is brought back with its original key.</summary>
    public sealed class MtRestoreUndelete
    {
        /// <summary>Path that reads a deleted object, with <c>{id}</c> for its key.</summary>
        public string GetPath { get; set; }

        /// <summary>Path that restores it (POST, no body), with <c>{id}</c> for its key.</summary>
        public string RestorePath { get; set; }

        /// <summary>True when Graph allows it only with a signed-in user (delegated), not app-only.</summary>
        public bool DelegatedOnly { get; set; }
    }

    /// <summary>A relationship restored with one request per related object (a group's members or owners).</summary>
    public sealed class MtRestoreChild
    {
        /// <summary>The property of the backed-up object that holds the sorted keys of the related objects.</summary>
        public string Property { get; set; }

        /// <summary>Path that adds one related object (POST), with <c>{id}</c> for the parent's key.</summary>
        public string AddPath { get; set; }

        /// <summary>The body of an add, with <c>{ref}</c> for the related object's key.</summary>
        public string AddBody { get; set; }

        /// <summary>Path that removes one related object (DELETE), with <c>{id}</c> and <c>{ref}</c>.</summary>
        public string RemovePath { get; set; }

        /// <summary>True when a parent must keep at least one (owners): the last one is never removed.</summary>
        public bool KeepOne { get; set; }

        /// <summary>A JSON property of the parent: when it is set (such as membershipRule), the relationship is not restored.</summary>
        public string SkipWhenSet { get; set; }
    }

    /// <summary>
    /// A relationship written as a whole list in one request (an Intune policy's assignments, sent to <c>{id}/assign</c>):
    /// the list in the backup replaces the list in the tenant when the two differ.
    /// </summary>
    public sealed class MtRestoreCollection
    {
        /// <summary>The property of the backed-up object that holds the list (a catalogue child read as objects).</summary>
        public string Property { get; set; }

        /// <summary>Path of the request that replaces the list, with <c>{id}</c> for the parent's key.</summary>
        public string Path { get; set; }

        /// <summary>HTTP method of the request: <c>POST</c> (default), <c>PUT</c> or <c>PATCH</c>.</summary>
        public string Method { get; set; } = "POST";

        /// <summary>The property of the request body that holds the list; defaults to <see cref="Property"/>.</summary>
        public string BodyProperty { get; set; }

        /// <summary>
        /// True when a create must carry the list in its own body (a compliance policy's scheduled actions): a recreated
        /// object gets the list with the POST, and only an update writes it with a request of its own.
        /// </summary>
        public bool CreateInBody { get; set; }
    }

    /// <summary>A value that is never sent in a write (the service refuses it), with why.</summary>
    /// <summary>
    /// For kind cmdlet: an on/off state the update cmdlet cannot set, written with its own cmdlets instead (an Exchange
    /// rule's State, set with Enable-/Disable-HostedContentFilterRule, or with -Enabled when the rule is created).
    /// </summary>
    public sealed class MtRestoreState
    {
        /// <summary>The property the get cmdlet returns the state in. Default State.</summary>
        public string Property { get; set; } = "State";

        /// <summary>The value meaning on. Default Enabled.</summary>
        public string Enabled { get; set; } = "Enabled";

        /// <summary>The value meaning off. Default Disabled.</summary>
        public string Disabled { get; set; } = "Disabled";

        /// <summary>The cmdlet that turns it on, such as Enable-HostedContentFilterRule.</summary>
        public string Enable { get; set; }

        /// <summary>The cmdlet that turns it off, such as Disable-HostedContentFilterRule.</summary>
        public string Disable { get; set; }

        /// <summary>The create cmdlet's switch for the state (Enabled, a true or false value), or empty when it has none.</summary>
        public string CreateParameter { get; set; } = "Enabled";
    }

    public sealed class MtRestoreOmitWhen
    {
        /// <summary>Top-level property.</summary>
        public string Property { get; set; }

        /// <summary>The value, as JSON text (<c>"Default"</c>).</summary>
        public string Value { get; set; }

        /// <summary>Why it is left out, shown as a warning on the step.</summary>
        public string Reason { get; set; }
    }

    /// <summary>The cmdlets a recipe of kind cmdlet runs (Exchange Online or Security &amp; Compliance, over REST).</summary>
    public sealed class MtRestoreCommands
    {
        /// <summary>The cmdlet that reads one object or the list, such as Get-HostedContentFilterPolicy.</summary>
        public string Get { get; set; }

        /// <summary>The cmdlet that changes an object, such as Set-HostedContentFilterPolicy.</summary>
        public string Update { get; set; }

        /// <summary>The cmdlet that creates one, such as New-HostedContentFilterPolicy.</summary>
        public string Create { get; set; }

        /// <summary>The cmdlet that deletes one, used only by the live eval to clean up its test objects.</summary>
        public string Remove { get; set; }
    }

    /// <summary>
    /// How objects of one catalogue type are restored: read from <c>recipe.json</c> under
    /// <c>powershell/assets/backup/restore/&lt;service&gt;/&lt;type&gt;/</c>. A recipe is data; the restore engine
    /// (<see cref="MtRestorePlanner"/>) does the work for every type the same way.
    /// </summary>
    /// <summary>
    /// Who wrote, tested and fixed a recipe. maester.dev credits these people on its contributors page and on the
    /// restore coverage page, and New-MtRestorePlan names them. Every recipe that ships with Maester has an author; a
    /// recipe of your own does not need credits.
    /// </summary>
    public sealed class MtRestoreCredits
    {
        /// <summary>GitHub login of the person who wrote the recipe.</summary>
        public string Author { get; set; }

        /// <summary>GitHub logins of other people who improved it.</summary>
        public string[] Contributors { get; set; } = Array.Empty<string>();

        /// <summary>People who ran the recipe's live evals (Invoke-MtRestoreEval) in their own test tenant and saw them pass.</summary>
        public MtRestoreTestCredit[] TestedBy { get; set; } = Array.Empty<MtRestoreTestCredit>();

        /// <summary>People who fixed a restore of this type that did not work.</summary>
        public MtRestoreIssueCredit[] FixedBy { get; set; } = Array.Empty<MtRestoreIssueCredit>();

        /// <summary>People who reported a restore of this type that did not work, where the report led to a fix.</summary>
        public MtRestoreIssueCredit[] ReportedBy { get; set; } = Array.Empty<MtRestoreIssueCredit>();

        private static readonly System.Text.RegularExpressions.Regex Login = new System.Text.RegularExpressions.Regex("^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$", System.Text.RegularExpressions.RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));
        private static readonly System.Text.RegularExpressions.Regex Day = new System.Text.RegularExpressions.Regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", System.Text.RegularExpressions.RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));

        /// <summary>True when the text is a GitHub login (letters, digits and single hyphens, at most 39 characters).</summary>
        public static bool IsLogin(string value) => !string.IsNullOrEmpty(value) && Login.IsMatch(value);

        internal void Validate(string type)
        {
            Contributors ??= Array.Empty<string>();
            TestedBy ??= Array.Empty<MtRestoreTestCredit>();
            FixedBy ??= Array.Empty<MtRestoreIssueCredit>();
            ReportedBy ??= Array.Empty<MtRestoreIssueCredit>();
            if (!IsLogin(Author)) throw new FormatException(type + ": credits.author must be a GitHub login.");
            foreach (string c in Contributors)
            {
                if (!IsLogin(c)) throw new FormatException(type + ": credits.contributors holds '" + c + "', which is not a GitHub login.");
            }
            foreach (var t in TestedBy)
            {
                if (t == null || !IsLogin(t.Github)) throw new FormatException(type + ": every credits.testedBy needs github, a GitHub login.");
                if (string.IsNullOrEmpty(t.Date) || !Day.IsMatch(t.Date) || !DateTime.TryParseExact(t.Date, "yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out _))
                {
                    throw new FormatException(type + ": credits.testedBy for " + t.Github + " needs date, as yyyy-MM-dd.");
                }
                t.Evals ??= Array.Empty<string>();
            }
            foreach (var list in new[] { FixedBy, ReportedBy })
            {
                foreach (var i in list)
                {
                    if (i == null || !IsLogin(i.Github)) throw new FormatException(type + ": every credits.fixedBy and credits.reportedBy needs github, a GitHub login.");
                    if (i.Issue < 0) throw new FormatException(type + ": credits issue numbers are positive.");
                }
            }
        }
    }

    /// <summary>A live test of a recipe: who ran it, when, and what passed.</summary>
    public sealed class MtRestoreTestCredit
    {
        /// <summary>GitHub login of the tester.</summary>
        public string Github { get; set; }

        /// <summary>The day the evals passed, yyyy-MM-dd.</summary>
        public string Date { get; set; }

        /// <summary>The Maester version the evals ran with.</summary>
        public string Maester { get; set; }

        /// <summary>How the eval signed in: AppOnly or Delegated.</summary>
        public string Auth { get; set; }

        /// <summary>The live evals that passed (L1 to L5).</summary>
        public string[] Evals { get; set; } = Array.Empty<string>();
    }

    /// <summary>A fix or a bug report, with the GitHub issue or pull request it came from.</summary>
    public sealed class MtRestoreIssueCredit
    {
        /// <summary>GitHub login of the person.</summary>
        public string Github { get; set; }

        /// <summary>The issue or pull request number in maester365/maester, or 0.</summary>
        public int Issue { get; set; }
    }

    public sealed class MtRestoreRecipe
    {
        private static readonly JsonSerializerOptions Options = new JsonSerializerOptions
        {
            PropertyNameCaseInsensitive = true,
            ReadCommentHandling = JsonCommentHandling.Skip,
            AllowTrailingCommas = true,
        };

        private static readonly HashSet<string> KnownOperations = new HashSet<string>(StringComparer.Ordinal) { "update", "create", "undelete" };

        /// <summary>The catalogue type, such as <c>entra/conditional-access-policy</c>.</summary>
        public string Type { get; set; }

        /// <summary>Graph API version of every request, <c>v1.0</c> or <c>beta</c>.</summary>
        public string ApiVersion { get; set; }

        /// <summary>The collection path (POST creates here). For a singleton, the object's path.</summary>
        public string ListPath { get; set; }

        /// <summary>The path of one object, with <c>{id}</c> for its key. For a singleton, the same as <see cref="ListPath"/>.</summary>
        public string ItemPath { get; set; }

        /// <summary>True for a type with one object per tenant (key empty), which is only ever updated.</summary>
        public bool Singleton { get; set; }

        /// <summary>The operations the recipe supports: <c>update</c>, <c>create</c>, <c>undelete</c>.</summary>
        public string[] Operations { get; set; } = Array.Empty<string>();

        /// <summary>Application or delegated permissions the writes need.</summary>
        public string[] Permissions { get; set; } = Array.Empty<string>();

        /// <summary>Properties (dotted paths) Graph sets itself: never sent, never compared.</summary>
        public string[] ReadOnly { get; set; } = Array.Empty<string>();

        /// <summary>
        /// HTTP method of an update: <c>PATCH</c> (default) sends the properties that differ; <c>PUT</c> sends the whole
        /// object (a settings catalog policy with its settings), for APIs that replace the object on update.
        /// </summary>
        public string UpdateMethod { get; set; } = "PATCH";

        /// <summary>Top-level properties that can be set only on create: sent in a POST, never in a PATCH, still compared.</summary>
        public string[] CreateOnly { get; set; } = Array.Empty<string>();

        /// <summary>Top-level properties sent in every PATCH, changed or not (named locations need <c>@odata.type</c>).</summary>
        public string[] AlwaysSend { get; set; } = Array.Empty<string>();

        /// <summary>Properties (dotted paths) Graph fills in with a default on create: not compared when the backup has no value.</summary>
        public string[] ServerDefaults { get; set; } = Array.Empty<string>();

        /// <summary>Array properties (dotted paths) whose order Graph does not keep: compared as sets.</summary>
        public string[] UnorderedArrays { get; set; } = Array.Empty<string>();

        /// <summary>The properties people tell objects apart by (offered as a match, never used on their own).</summary>
        public string[] NaturalKey { get; set; } = Array.Empty<string>();

        /// <summary>Properties that hold keys of other objects.</summary>
        public MtRestoreDependency[] DependsOn { get; set; } = Array.Empty<MtRestoreDependency>();

        /// <summary>Relationships restored with a request per related object.</summary>
        public MtRestoreChild[] Children { get; set; } = Array.Empty<MtRestoreChild>();

        /// <summary>Relationships written as a whole list in one request.</summary>
        public MtRestoreCollection[] Collections { get; set; } = Array.Empty<MtRestoreCollection>();

        /// <summary>Property values that block a restore of the object.</summary>
        public MtRestoreBlockWhen[] BlockWhen { get; set; } = Array.Empty<MtRestoreBlockWhen>();

        /// <summary>How a deleted object is brought back with its key, or null.</summary>
        public MtRestoreUndelete Undelete { get; set; }

        /// <summary>
        /// The path a create posts to, when it is not the list path (a role assignment schedule is read from
        /// /roleManagement/directory/roleAssignmentSchedules and created at /roleManagement/directory/roleAssignments).
        /// </summary>
        public string CreatePath { get; set; }

        /// <summary>The path a create is sent to: <see cref="CreatePath"/>, or the list path.</summary>
        public string CreateTarget => string.IsNullOrEmpty(CreatePath) ? ListPath : CreatePath;

        /// <summary>
        /// How objects of the type that the tenant has and the backup does not are removed when a whole type is
        /// restored with -RemoveAdded, or null when they never are.
        /// </summary>
        public MtRestoreRemove Remove { get; set; }

        /// <summary>Most write requests a second for the type (Conditional Access: 1), or 0 for no limit.</summary>
        public double RateLimitPerSecond { get; set; }

        /// <summary><c>low</c>, <c>medium</c> or <c>high</c>: what a wrong restore of the type can break.</summary>
        public string Risk { get; set; } = "medium";

        /// <summary>Notes for people and agents: what the recipe does not restore, and why.</summary>
        public string Notes { get; set; } = string.Empty;

        /// <summary>How Invoke-MtRestoreEval tests the recipe live in a test tenant, or null when it has no live eval.</summary>
        public MtRestoreEval Eval { get; set; }

        /// <summary>Who wrote, tested and fixed the recipe, or null for a recipe of your own.</summary>
        public MtRestoreCredits Credits { get; set; }

        /// <summary>graph (the default): writes go to Microsoft Graph. cmdlet: writes run Exchange Online or Security &amp;
        /// Compliance cmdlets over REST, named in commands.</summary>
        public string Kind { get; set; } = "graph";

        /// <summary>For kind cmdlet: exchange or compliance.</summary>
        public string Endpoint { get; set; }

        /// <summary>For kind cmdlet: the cmdlets to run.</summary>
        public MtRestoreCommands Commands { get; set; }

        /// <summary>For kind cmdlet: the parameter that names the object to change (Identity).</summary>
        public string IdentityParameter { get; set; } = "Identity";

        /// <summary>For kind cmdlet: the parameter that names a new object (Name).</summary>
        public string NameParameter { get; set; } = "Name";

        /// <summary>
        /// The properties a restore compares and writes. When set, every other property is left out of the comparison:
        /// a cmdlet returns many properties its Set- cmdlet does not take. Required for kind cmdlet.
        /// </summary>
        public string[] Writable { get; set; } = Array.Empty<string>();

        /// <summary>
        /// Values a write leaves out because the service refuses them (an Exchange policy's IntraOrgFilterState
        /// "Default"), with the reason. The object keeps whatever the service sets.
        /// </summary>
        public MtRestoreOmitWhen[] OmitWhen { get; set; } = Array.Empty<MtRestoreOmitWhen>();

        /// <summary>
        /// For kind cmdlet: the parameters the create cmdlet takes, when it takes fewer than the update cmdlet
        /// (New-RemoteDomain takes only Name and DomainName). A recreate sends these to New-, then the rest to Set-.
        /// Empty: New- gets every writable property.
        /// </summary>
        public string[] CreateParameters { get; set; } = Array.Empty<string>();

        /// <summary>For kind cmdlet: an on/off state written with Enable-/Disable- cmdlets rather than the update cmdlet.</summary>
        public MtRestoreState State { get; set; }

        /// <summary>True when the writes run cmdlets rather than Graph requests.</summary>
        public bool IsCmdlet => string.Equals(Kind, "cmdlet", StringComparison.Ordinal);

        /// <summary>The path of a state cmdlet (<c>/exchange/Enable-HostedContentFilterRule</c>).</summary>
        public string StatePath(bool on) => State == null ? null : "/" + Endpoint + "/" + (on ? State.Enable : State.Disable);

        /// <summary>The method of a create request: POST, or CMDLET for a cmdlet recipe.</summary>
        public string CreateMethod => IsCmdlet ? "CMDLET" : "POST";

        /// <summary>True when the recipe supports the operation.</summary>
        public bool Supports(string operation) => Array.IndexOf(Operations ?? Array.Empty<string>(), operation) >= 0;

        /// <summary>The path of the object with the key.</summary>
        public string PathFor(string key) => Singleton || IsCmdlet ? ItemPath : ItemPath.Replace("{id}", Uri.EscapeDataString(key ?? string.Empty), StringComparison.Ordinal);

        /// <summary>Reads and checks a recipe.</summary>
        /// <exception cref="FormatException">The JSON is not a valid recipe; the message says what is wrong.</exception>
        public static MtRestoreRecipe Parse(string json)
        {
            if (string.IsNullOrWhiteSpace(json)) throw new FormatException("A recipe is empty.");
            MtRestoreRecipe recipe;
            try
            {
                recipe = JsonSerializer.Deserialize<MtRestoreRecipe>(json, Options);
            }
            catch (JsonException ex)
            {
                throw new FormatException("A recipe is not valid JSON: " + ex.Message, ex);
            }
            if (recipe == null) throw new FormatException("A recipe is empty.");
            recipe.Validate();
            return recipe;
        }

        /// <summary>Reads every <c>recipe.json</c> under a folder, keyed by type.</summary>
        public static Dictionary<string, MtRestoreRecipe> LoadFolder(string root)
        {
            var recipes = new Dictionary<string, MtRestoreRecipe>(StringComparer.Ordinal);
            if (string.IsNullOrEmpty(root) || !Directory.Exists(root)) return recipes;
            var files = Directory.GetFiles(root, "recipe.json", SearchOption.AllDirectories);
            Array.Sort(files, StringComparer.Ordinal);
            foreach (string file in files)
            {
                MtRestoreRecipe recipe;
                try
                {
                    recipe = Parse(File.ReadAllText(file));
                }
                catch (FormatException ex)
                {
                    throw new FormatException(file + ": " + ex.Message, ex);
                }
                if (recipes.ContainsKey(recipe.Type)) throw new FormatException(file + ": a second recipe for " + recipe.Type + ".");
                recipes[recipe.Type] = recipe;
            }
            return recipes;
        }

        private static readonly System.Text.RegularExpressions.Regex CommandName = new System.Text.RegularExpressions.Regex("^(Get|Set|New|Remove|Enable|Disable)-[A-Za-z0-9]+$", System.Text.RegularExpressions.RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));

        // A cmdlet recipe names commands instead of paths. Its requests are written as CMDLET /<endpoint>/<command>, with the
        // parameters as the body, so the planner, the runner's checks and the journal treat them like Graph requests.
        private void ValidateCmdlet()
        {
            if (Endpoint != "exchange" && Endpoint != "compliance" && Endpoint != "teams" && Endpoint != "sharepoint") throw new FormatException(Type + ": a cmdlet recipe needs endpoint exchange, compliance, teams or sharepoint.");
            if (Commands == null || string.IsNullOrWhiteSpace(Commands.Get)) throw new FormatException(Type + ": a cmdlet recipe needs commands.get.");
            foreach (string c in new[] { Commands.Get, Commands.Update, Commands.Create, Commands.Remove })
            {
                if (c != null && !CommandName.IsMatch(c)) throw new FormatException(Type + ": '" + c + "' is not a cmdlet name such as Set-HostedContentFilterPolicy.");
            }
            if (Writable == null || Writable.Length == 0) throw new FormatException(Type + ": a cmdlet recipe needs writable, the properties its cmdlets take.");
            if (State != null)
            {
                if (string.IsNullOrWhiteSpace(State.Property) || string.IsNullOrWhiteSpace(State.Enabled) || string.IsNullOrWhiteSpace(State.Disabled)) throw new FormatException(Type + ": state needs property, enabled and disabled.");
                foreach (string c in new[] { State.Enable, State.Disable })
                {
                    if (string.IsNullOrWhiteSpace(c) || !CommandName.IsMatch(c)) throw new FormatException(Type + ": state needs enable and disable cmdlets, such as Enable-HostedContentFilterRule.");
                }
                if (!State.Enable.StartsWith("Enable-", StringComparison.Ordinal) || !State.Disable.StartsWith("Disable-", StringComparison.Ordinal)) throw new FormatException(Type + ": state.enable must be an Enable- cmdlet and state.disable a Disable- cmdlet.");
                if (Array.IndexOf(Writable, State.Property) >= 0) throw new FormatException(Type + ": " + State.Property + " is the state; leave it out of writable.");
            }
            if (string.IsNullOrWhiteSpace(IdentityParameter)) IdentityParameter = "Identity";
            if (string.IsNullOrWhiteSpace(NameParameter)) NameParameter = "Name";
            if (Children != null && Children.Length > 0 || Collections != null && Collections.Length > 0 || Undelete != null)
            {
                throw new FormatException(Type + ": a cmdlet recipe has no children, collections or undelete.");
            }
            foreach (string op in Operations ?? Array.Empty<string>())
            {
                if (op == "update" && string.IsNullOrWhiteSpace(Commands.Update)) throw new FormatException(Type + ": operation update needs commands.update.");
                if (op == "create" && string.IsNullOrWhiteSpace(Commands.Create)) throw new FormatException(Type + ": operation create needs commands.create.");
                if (op == "undelete") throw new FormatException(Type + ": a cmdlet recipe cannot undelete.");
            }
            ApiVersion = "cmdlet";
            ItemPath = "/" + Endpoint + "/" + (Commands.Update ?? Commands.Get);
            ListPath = "/" + Endpoint + "/" + (Commands.Create ?? Commands.Get);
            UpdateMethod = "CMDLET";
        }

        private void Validate()
        {
            Operations ??= Array.Empty<string>();
            Permissions ??= Array.Empty<string>();
            ReadOnly ??= Array.Empty<string>();
            CreateOnly ??= Array.Empty<string>();
            AlwaysSend ??= Array.Empty<string>();
            ServerDefaults ??= Array.Empty<string>();
            UnorderedArrays ??= Array.Empty<string>();
            NaturalKey ??= Array.Empty<string>();
            DependsOn ??= Array.Empty<MtRestoreDependency>();
            Children ??= Array.Empty<MtRestoreChild>();
            Collections ??= Array.Empty<MtRestoreCollection>();
            UpdateMethod = string.IsNullOrWhiteSpace(UpdateMethod) ? "PATCH" : UpdateMethod.ToUpperInvariant();
            BlockWhen ??= Array.Empty<MtRestoreBlockWhen>();
            Notes ??= string.Empty;
            Writable ??= Array.Empty<string>();
            CreateParameters ??= Array.Empty<string>();
            if (CreateParameters.Length > 0 && Kind?.Trim().ToLowerInvariant() != "cmdlet") throw new FormatException(Type + ": createParameters is for cmdlet recipes.");
            foreach (string c in CreateParameters)
            {
                if (string.IsNullOrWhiteSpace(c)) throw new FormatException(Type + ": createParameters holds an empty name.");
            }
            OmitWhen ??= Array.Empty<MtRestoreOmitWhen>();
            foreach (var o in OmitWhen)
            {
                if (o == null || string.IsNullOrWhiteSpace(o.Property) || o.Value == null) throw new FormatException(Type + ": every omitWhen needs property and value.");
                try { System.Text.Json.Nodes.JsonNode.Parse(o.Value); }
                catch (System.Text.Json.JsonException) { throw new FormatException(Type + ": omitWhen " + o.Property + " value must be JSON text, such as a quoted string."); }
            }
            Kind = string.IsNullOrWhiteSpace(Kind) ? "graph" : Kind.Trim().ToLowerInvariant();
            if (Kind != "graph" && Kind != "cmdlet") throw new FormatException(Type + ": kind must be graph or cmdlet.");
            if (IsCmdlet) ValidateCmdlet();

            if (string.IsNullOrWhiteSpace(Type) || Type.IndexOf('/') <= 0) throw new FormatException("type must be a catalogue type such as entra/conditional-access-policy.");
            if (!IsCmdlet && ApiVersion != "v1.0" && ApiVersion != "beta") throw new FormatException(Type + ": apiVersion must be v1.0 or beta.");
            if (string.IsNullOrWhiteSpace(ListPath) || !ListPath.StartsWith("/", StringComparison.Ordinal)) throw new FormatException(Type + ": listPath must start with /.");
            if (string.IsNullOrWhiteSpace(ItemPath) || !ItemPath.StartsWith("/", StringComparison.Ordinal)) throw new FormatException(Type + ": itemPath must start with /.");
            if (!IsCmdlet && !Singleton && ItemPath.IndexOf("{id}", StringComparison.Ordinal) < 0) throw new FormatException(Type + ": itemPath must hold {id}.");
            if (Operations.Length == 0) throw new FormatException(Type + ": operations is empty.");
            foreach (string op in Operations)
            {
                if (!KnownOperations.Contains(op)) throw new FormatException(Type + ": unknown operation '" + op + "' (update, create, undelete).");
            }
            if (Singleton && (Supports("create") || Supports("undelete"))) throw new FormatException(Type + ": a singleton is only updated.");
            if (Supports("undelete") && (Undelete == null || string.IsNullOrWhiteSpace(Undelete.GetPath) || string.IsNullOrWhiteSpace(Undelete.RestorePath)))
            {
                throw new FormatException(Type + ": operation undelete needs undelete.getPath and undelete.restorePath.");
            }
            if (CreatePath != null && (IsCmdlet || !CreatePath.StartsWith("/", StringComparison.Ordinal) || CreatePath.IndexOf("{", StringComparison.Ordinal) >= 0))
            {
                throw new FormatException(Type + ": createPath is for Graph recipes, starts with / and holds no {id}.");
            }
            if (Remove != null && (IsCmdlet || Singleton || string.IsNullOrWhiteSpace(Remove.Path) || !Remove.Path.StartsWith("/", StringComparison.Ordinal) ||
                Remove.Path.IndexOf("{id}", StringComparison.Ordinal) < 0))
            {
                throw new FormatException(Type + ": remove is for Graph recipes of a type with many objects, and remove.path starts with / and holds {id}.");
            }
            if (Remove != null)
            {
                Remove.KeepLast ??= new List<MtRestoreKeepLast>();
                foreach (var k in Remove.KeepLast)
                {
                    if (k == null || string.IsNullOrWhiteSpace(k.Label) || k.Where == null || k.Where.Count == 0) throw new FormatException(Type + ": each remove.keepLast has a label and a where with at least one property.");
                }
            }
            if (Risk != "low" && Risk != "medium" && Risk != "high") throw new FormatException(Type + ": risk must be low, medium or high.");
            foreach (var d in DependsOn)
            {
                if (d == null || string.IsNullOrWhiteSpace(d.Path) || !d.Path.StartsWith("$.", StringComparison.Ordinal)) throw new FormatException(Type + ": every dependsOn needs a path starting $.");
                if (string.IsNullOrWhiteSpace(d.Type)) throw new FormatException(Type + ": dependsOn " + d.Path + " needs a type.");
                d.Ignore ??= Array.Empty<string>();
            }
            foreach (var b in BlockWhen)
            {
                if (b == null || string.IsNullOrWhiteSpace(b.Property) || string.IsNullOrWhiteSpace(b.Value) || string.IsNullOrWhiteSpace(b.Reason))
                {
                    throw new FormatException(Type + ": every blockWhen needs property, value and reason.");
                }
            }
            foreach (var c in Children)
            {
                if (c == null || string.IsNullOrWhiteSpace(c.Property) || string.IsNullOrWhiteSpace(c.AddPath) || string.IsNullOrWhiteSpace(c.AddBody))
                {
                    throw new FormatException(Type + ": every child needs property, addPath and addBody.");
                }
            }
            if (!IsCmdlet && UpdateMethod != "PATCH" && UpdateMethod != "PUT") throw new FormatException(Type + ": updateMethod must be PATCH or PUT.");
            var listed = new HashSet<string>(StringComparer.Ordinal);
            foreach (var c in Children) listed.Add(c.Property);
            foreach (var c in Collections)
            {
                if (c == null || string.IsNullOrWhiteSpace(c.Property) || string.IsNullOrWhiteSpace(c.Path)) throw new FormatException(Type + ": every collection needs property and path.");
                if (!c.Path.StartsWith("/", StringComparison.Ordinal) || c.Path.IndexOf("{id}", StringComparison.Ordinal) < 0) throw new FormatException(Type + ": collection " + c.Property + " path must start with / and hold {id}.");
                c.Method = string.IsNullOrWhiteSpace(c.Method) ? "POST" : c.Method.ToUpperInvariant();
                if (c.Method != "POST" && c.Method != "PUT" && c.Method != "PATCH") throw new FormatException(Type + ": collection " + c.Property + " method must be POST, PUT or PATCH.");
                if (string.IsNullOrWhiteSpace(c.BodyProperty)) c.BodyProperty = c.Property;
                if (!listed.Add(c.Property)) throw new FormatException(Type + ": " + c.Property + " is listed twice in children and collections.");
            }
            Eval?.Validate(this);
            Credits?.Validate(Type);
        }
    }
}
