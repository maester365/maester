using System;
using System.Buffers.Text;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Maester.Engine.Backup.Share
{
    /// <summary>
    /// Takes people and devices out of a backup's words, for a share. A user becomes "User 12" and a device "Device 3", the same
    /// in every object, so what belongs together still does. Object IDs stay: they mean nothing outside the tenant, keep the links
    /// between objects, and let the customer look up whom the consultant is asking about.
    ///
    /// A user or device keeps only the properties named here, so a property Microsoft adds is left out until someone allows it.
    /// In every other object it replaces: directory objects of a person or device inside it, every email address and sign-in name
    /// except a group's own, the full names and device names the backup knows, and phone numbers; also inside base64, where scripts
    /// and app metadata are. A name typed in a description that is no user's full name is not found; the help of
    /// Protect-MtReport says so.
    ///
    /// Maester Pro redacts what it shares with the same rules, so a change here is made there too.
    /// </summary>
    internal sealed class MtPeopleRedactor
    {
        internal const string User = "entra/user";
        internal const string Device = "entra/device";
        private const string CorporateDevice = "intune/corporate-device-identifier";
        private const string Domain = "@redacted.invalid";
        private const string Phone = "Redacted phone number";

        private static readonly HashSet<string> UserKeeps = new(StringComparer.OrdinalIgnoreCase)
        {
            "id", "accountEnabled", "userType", "creationType", "externalUserState", "externalUserStateChangeDateTime", "usageLocation",
            "assignedLicenses", "passwordPolicies", "createdDateTime", "isResourceAccount", "onPremisesSyncEnabled", "showInAddressList", "@odata.type",
        };

        private static readonly HashSet<string> DeviceKeeps = new(StringComparer.OrdinalIgnoreCase)
        {
            "id", "deviceId", "accountEnabled", "operatingSystem", "operatingSystemVersion", "trustType", "profileType", "deviceOwnership",
            "enrollmentType", "isCompliant", "isManaged", "complianceExpirationDateTime", "manufacturer", "model", "mdmAppId",
            "registrationDateTime", "createdDateTime", "onPremisesSyncEnabled", "@odata.type",
            // A corporate device identifier (Intune): what it is for, never the serial number or IMEI.
            "importedDeviceIdentityType", "enrollmentState", "platform", "lastModifiedDateTime",
        };

        /// <summary>Properties whose text is a person's name, whoever it is.</summary>
        private static readonly HashSet<string> PersonProperties = new(StringComparer.OrdinalIgnoreCase)
        {
            "createdBy", "createdByUser", "createdByUserName", "modifiedBy", "lastModifiedBy", "lastModifiedByUser", "lastModifiedByUserName", "updatedBy",
            "givenName", "surname", "firstName", "lastName", "middleName", "initials", "preferredName", "phoneticDisplayName", "simpleDisplayName", "userDisplayName", "userName", "ownerName", "contactName",
        };

        /// <summary>Properties whose whole value is an account's name, in Exchange, Purview and Teams objects.</summary>
        private static readonly HashSet<string> AccountProperties = new(StringComparer.OrdinalIgnoreCase)
        {
            "alias", "mailNickname", "samAccountName", "onPremisesSamAccountName", "identity", "user", "userId", "owner", "owners", "managedBy", "member", "members",
            "trustee", "mailbox", "grantSendOnBehalfTo", "acceptMessagesOnlyFrom", "rejectMessagesFrom", "moderatedBy",
            "exchangeLocation", "exchangeLocationException",
        };

        /// <summary>Properties only a mailbox or another recipient has: beside one of them, "Name" and "Identity" are an account's name too.</summary>
        private static readonly string[] RecipientProperties = ["Alias", "RecipientType", "RecipientTypeDetails", "PrimarySmtpAddress", "WindowsLiveID"];

        /// <summary>A text that takes longer than this stops the locking, so nothing is shared half replaced.</summary>
        private static readonly TimeSpan Slowest = TimeSpan.FromSeconds(10);

        private static readonly Regex AddressPattern = new Regex(@"[\p{L}\p{N}._%+'#&!~$-]+(?:@|%40)(?!odata\.)[\p{L}\p{N}-]+(?:\.[\p{L}\p{N}-]+)*\.\p{L}{2,}", RegexOptions.CultureInvariant | RegexOptions.Compiled, Slowest);

        private static readonly Regex DomainAccountPattern = new Regex(@"(?<![\p{L}\p{N}\\/%$.:_-])(?!HK(?:LM|CU|CR|U|CC|EY_[A-Z_]+)\\)(?<domain>[\p{L}\p{N}.-]+\\)(?<account>[\p{L}\p{N}._-]+)(?![\\\p{L}\p{N}])", RegexOptions.CultureInvariant | RegexOptions.IgnoreCase | RegexOptions.Compiled, Slowest);

        /// <summary>The owner's part of a OneDrive address: their sign-in name with everything but letters and digits as <c>_</c>.</summary>
        private static readonly Regex OneDrivePattern = new Regex(@"(?<=/personal/)[^/?#\s""'<>,;]+", RegexOptions.CultureInvariant | RegexOptions.IgnoreCase | RegexOptions.Compiled, Slowest);

        /// <summary>A mailbox folder (<c>account:\Calendar</c>), or the last part of an Exchange or directory name (<c>cn=account</c>).</summary>
        private static readonly Regex MailboxPattern = new Regex(@"^(?<account>[\p{L}\p{N}._-]+)(?=:\\)|(?<=\bcn=)(?<prefix>(?:[0-9a-f]{32}-)?)(?<account>[^,/=]+)", RegexOptions.CultureInvariant | RegexOptions.IgnoreCase | RegexOptions.Compiled, Slowest);

        private static readonly Regex PhoneProperty = new Regex(@"(?:^|[a-z])(?:phones?|(?:tele)?phone_?numbers?|telephones?|fax(?:es)?|fax_?numbers?|mobile_?numbers?|mobile|pagers?|dial_?out_?numbers?|line_?uris?)$", RegexOptions.CultureInvariant | RegexOptions.IgnoreCase | RegexOptions.Compiled, Slowest);

        /// <summary>A phone number written with its country, in any text. "UTC+10" and what base64 holds are none.</summary>
        private static readonly Regex PhonePattern = new Regex(@"(?<![\p{L}\p{N}+])\+[1-9](?:[ .()-]{0,2}[0-9]){7,14}(?![\p{L}\p{N}+])", RegexOptions.CultureInvariant | RegexOptions.Compiled, Slowest);

        /// <summary>A name in a script that writes without spaces, so that it can stand anywhere in a text. The name itself may have one.</summary>
        private static readonly Regex Unspaced = new Regex(@"^[\p{IsCJKUnifiedIdeographs}\p{IsCJKUnifiedIdeographsExtensionA}\p{IsCJKCompatibilityIdeographs}\u3005-\u3007\p{IsHiragana}\p{IsKatakana}\p{IsHangulSyllables}]+(?:\s+[\p{IsCJKUnifiedIdeographs}\p{IsCJKUnifiedIdeographsExtensionA}\p{IsCJKCompatibilityIdeographs}\u3005-\u3007\p{IsHiragana}\p{IsKatakana}\p{IsHangulSyllables}]+)*$", RegexOptions.CultureInvariant | RegexOptions.Compiled, Slowest);

        private static readonly Regex WordPattern = new Regex(@"[\p{L}\p{N}]+", RegexOptions.CultureInvariant | RegexOptions.Compiled, Slowest);

        private readonly Dictionary<string, string> people = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, string> devices = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, string> addresses = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, string> accounts = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, string> strangers = new(StringComparer.OrdinalIgnoreCase);
        private readonly HashSet<string> kept = new(StringComparer.OrdinalIgnoreCase);
        /// <summary>Names of one word: too common to look for in a text, but a property that holds an account can hold one.</summary>
        private readonly Dictionary<string, string> singles = new(StringComparer.OrdinalIgnoreCase);
        /// <summary>What apps and groups are called, and what accounts that look like nobody's are called.</summary>
        private readonly HashSet<string> things = new(StringComparer.OrdinalIgnoreCase);
        private readonly HashSet<string> shared = new(StringComparer.OrdinalIgnoreCase);
        private readonly HashSet<string> personal = new(StringComparer.OrdinalIgnoreCase);
        /// <summary>Full names to look for inside a text, by their first word; the longest first.</summary>
        private readonly Dictionary<string, List<(string Name, int Offset, string Label)>> names = new(StringComparer.OrdinalIgnoreCase);
        private static readonly UTF8Encoding StrictUtf8 = new(encoderShouldEmitUTF8Identifier: false, throwOnInvalidBytes: true);
        private readonly List<(string Name, string Label)> unspaced = [];
        private int unknownAddresses;

        private MtPeopleRedactor()
        {
        }

        /// <summary>A type that lists people or devices one by one.</summary>
        public static bool IsPeople(string type) => type is User or Device or CorporateDevice;

        /// <summary>Reads who and what the backup names, before anything is replaced.</summary>
        public static MtPeopleRedactor For(IReadOnlyList<MtBackupStore.ManifestObject> listed, Func<string, JsonObject> read)
        {
            var redactor = new MtPeopleRedactor();
            // Users and devices first, so that the numbers follow them and not whoever another object mentions.
            foreach (var entry in listed.OrderBy(entry => IsPeople(entry.Type) ? 0 : 1))
            {
                var body = read(entry.Sha256)?["object"];
                if (body == null) continue;
                switch (entry.Type)
                {
                    case User when body is JsonObject user:
                        redactor.AddPerson(user);
                        if (Value(user, "displayName")?.Trim() is { } called) (LooksShared(user) ? redactor.shared : redactor.personal).Add(called);
                        break;
                    case Device when body is JsonObject device:
                        redactor.AddDevice(device);
                        break;
                    case "entra/group" when body is JsonObject group:
                        redactor.Keep(group);
                        redactor.things.Add(Value(group, "displayName")?.Trim() ?? string.Empty);
                        redactor.Learn(body);
                        break;
                    default:
                        if (entry.Type is "entra/application" or "entra/service-principal" && body is JsonObject app) redactor.things.Add(Value(app, "displayName")?.Trim() ?? string.Empty);
                        redactor.Learn(body);
                        break;
                }
            }
            // A shared mailbox called like the app it serves must not rename the app.
            bool Thing(string name) => redactor.shared.Contains(name) && redactor.things.Contains(name) && !redactor.personal.Contains(name);
            foreach (var list in redactor.names.Values) list.RemoveAll(known => Thing(known.Name));
            foreach (var name in redactor.singles.Keys.Where(Thing).ToList()) redactor.singles.Remove(name);
            redactor.unspaced.RemoveAll(known => Thing(known.Name));
            redactor.unspaced.Sort((a, b) => b.Name.Length.CompareTo(a.Name.Length));
            foreach (var list in redactor.names.Values) list.Sort((a, b) => b.Name.Length.CompareTo(a.Name.Length));
            return redactor;
        }

        /// <summary>Redacts an object file in place: its header, and its object.</summary>
        public void Envelope(string type, JsonObject document)
        {
            var body = document["object"];
            string name = null;
            if (IsPeople(type) && body is JsonObject one)
            {
                var id = Value(one, "id") ?? string.Empty;
                name = type == User ? Label(people, id, "User") : Label(devices, id, "Device");
                Reduce(one, type == User ? UserKeeps : DeviceKeeps, name, type == User);
            }
            else
            {
                document["object"] = Node(body, null);
            }
            if (document["$maester"] is JsonObject header)
            {
                header["key"] = Text(Value(header, "key"));
                header["name"] = name ?? Text(Value(header, "name"));
                header["source"] = Text(Value(header, "source"));
                // The hash of what was there would confirm a guess of it.
                header["contentHash"] = MtBackupJson.Sha256Hex(document["object"]?.ToJsonString() ?? "null");
            }
        }

        /// <summary>A text without the people and devices in it.</summary>
        public string Text(string text)
        {
            if (string.IsNullOrEmpty(text)) return text;
            if (Decoded(text) is var (inside, encoding))
            {
                var redacted = Plain(inside);
                if (redacted != inside) return Convert.ToBase64String(encoding.GetBytes(redacted));
            }
            return Plain(text);
        }

        /// <summary>What a base64 text says, and how it was written, when it holds words and not a picture or a key.</summary>
        private static (string Text, Encoding Encoding)? Decoded(string text)
        {
            if (text.Length < 8 || !Base64.IsValid(text)) return null;
            var bytes = Convert.FromBase64String(text);
            // Windows PowerShell writes UTF-16, where every other byte of plain English is zero. A mark at the start stays in the text.
            var zeros = 0;
            for (var i = 1; i < bytes.Length; i += 2) zeros += bytes[i] == 0 ? 1 : 0;
            if (bytes.Length % 2 == 0 && (bytes is [0xFF, 0xFE, ..] || zeros > bytes.Length / 4)) return (Encoding.Unicode.GetString(bytes), Encoding.Unicode);
            if (bytes.Any(b => b < 32 && b is not (9 or 10 or 12 or 13))) return null;
            try
            {
                return (StrictUtf8.GetString(bytes), StrictUtf8);
            }
            catch (ArgumentException)
            {
                return (Encoding.Latin1.GetString(bytes), Encoding.Latin1); // An older script: every byte comes back as it was.
            }
        }

        private string Plain(string text)
        {
            if (text.Contains('@', StringComparison.Ordinal) || text.Contains("%40", StringComparison.Ordinal))
            {
                text = AddressPattern.Replace(text, match => Address(match.Value.Replace("%40", "@", StringComparison.Ordinal)));
            }
            if (text.Contains("/personal/", StringComparison.OrdinalIgnoreCase))
            {
                text = OneDrivePattern.Replace(text, match => Address(match.Value).Split('@')[0]);
            }
            if (accounts.Count > 0)
            {
                if (text.Contains('\\', StringComparison.Ordinal))
                {
                    text = DomainAccountPattern.Replace(text, match => match.Groups["domain"].Value + Account(match.Groups["account"].Value));
                }
                if (text.Contains(":\\", StringComparison.Ordinal) || text.Contains("cn=", StringComparison.OrdinalIgnoreCase))
                {
                    text = MailboxPattern.Replace(text, match => match.Groups["prefix"].Value + Account(match.Groups["account"].Value));
                }
            }
            if (text.Contains('+', StringComparison.Ordinal)) text = PhonePattern.Replace(text, Phone);
            foreach (var (name, label) in unspaced) text = text.Replace(name, label, StringComparison.Ordinal);
            return names.Count == 0 ? text : Names(text);
        }

        // --- Learning who there is ---------------------------------------------------------------------------------------

        private void AddPerson(JsonObject user)
        {
            if (Value(user, "id") is not { Length: > 0 } id) return;
            var label = Label(people, id, "User");
            var address = label.ToLowerInvariant().Replace(' ', '-') + Domain;
            foreach (var property in new[] { "userPrincipalName", "mail", "email", "onPremisesUserPrincipalName" })
            {
                if (Value(user, property) is not { Length: > 0 } text) continue;
                addresses.TryAdd(text, address);
                addresses.TryAdd(string.Concat(text.Select(c => char.IsLetterOrDigit(c) ? c : '_')), address); // Its OneDrive's address.
            }
            foreach (var property in new[] { "proxyAddresses", "otherMails", "imAddresses" })
            {
                foreach (var item in (user[property] as JsonArray ?? []).OfType<JsonValue>())
                {
                    foreach (Match match in AddressPattern.Matches(item.ToString())) addresses.TryAdd(match.Value, address);
                }
            }
            foreach (var property in new[] { "onPremisesSamAccountName", "mailNickname" })
            {
                if (Value(user, property) is { Length: > 2 } account) accounts.TryAdd(account, address[..^Domain.Length]);
            }
            if (Value(user, "displayName")?.Trim() is { Length: > 2 } single && !single.Contains(' ', StringComparison.Ordinal)) singles.TryAdd(single, label);
            AddName(Value(user, "displayName"), label);
            if (Value(user, "givenName") is { Length: > 0 } given && Value(user, "surname") is { Length: > 0 } family)
            {
                AddName(given + " " + family, label);
                AddName(family + ", " + given, label);
            }
        }

        private void AddDevice(JsonObject device)
        {
            if (Value(device, "id") is { Length: > 0 } id) AddName(Value(device, "displayName"), Label(devices, id, "Device"));
        }

        private void Keep(JsonObject group)
        {
            if (Value(group, "mail") is { Length: > 0 } mail) kept.Add(mail);
            foreach (var item in (group["proxyAddresses"] as JsonArray ?? []).OfType<JsonValue>())
            {
                foreach (Match match in AddressPattern.Matches(item.ToString())) kept.Add(match.Value);
            }
        }

        /// <summary>People and devices other objects carry whole: a creator, an owner, a member read with its name.</summary>
        private void Learn(JsonNode node, string property = null)
        {
            switch (node)
            {
                case JsonObject o:
                    if (IsPerson(o, property)) AddPerson(o);
                    else if (IsDevice(o, property)) AddDevice(o);
                    foreach (var (name, value) in o) Learn(value, name);
                    break;
                case JsonArray array:
                    foreach (var item in array) Learn(item, property);
                    break;
                default:
                    break;
            }
        }

        /// <summary>
        /// Only a name that stands out is looked for in other texts: one with a space, one of three or more Chinese, Japanese or Korean
        /// characters, or a device's with a digit or a hyphen. A user called
        /// "Admin" or "All" must not change a setting of that value.
        /// </summary>
        private void AddName(string name, string label)
        {
            name = name?.Trim();
            if (name is not { Length: >= 3 }) return;
            if (Unspaced.IsMatch(name))
            {
                if (!unspaced.Any(known => known.Name == name)) unspaced.Add((name, label));
                return;
            }
            if (!(name.Any(char.IsWhiteSpace) || (label.StartsWith("Device", StringComparison.Ordinal) && name.Length >= 6 && name.Any(c => char.IsAsciiDigit(c) || c == '-')))) return;
            var first = WordPattern.Match(name);
            if (!first.Success) return;
            if (!names.TryGetValue(first.Value, out var list)) names[first.Value] = list = [];
            if (!list.Any(known => string.Equals(known.Name, name, StringComparison.OrdinalIgnoreCase))) list.Add((name, first.Index, label));
        }

        // --- Replacing ---------------------------------------------------------------------------------------------------

        private JsonNode Node(JsonNode node, string property)
        {
            switch (node)
            {
                case JsonObject o:
                    if (IsPerson(o, property))
                    {
                        Reduce(o, UserKeeps, Value(o, "id") is { Length: > 0 } id ? Label(people, id, "User") : Person(Value(o, "displayName") ?? Value(o, "userPrincipalName") ?? Value(o, "email") ?? "?"), person: true);
                        return o.DeepClone();
                    }
                    if (IsDevice(o, property))
                    {
                        Reduce(o, DeviceKeeps, Label(devices, Value(o, "id") ?? string.Empty, "Device"), person: false);
                        return o.DeepClone();
                    }
                    var next = new JsonObject();
                    var recipient = RecipientProperties.Any(o.ContainsKey);
                    foreach (var (name, value) in o) next[Text(name)] = value is JsonValue && Named(o, name) is { } label ? JsonValue.Create(label) : Node(value, recipient && (name.Equals("Name", StringComparison.OrdinalIgnoreCase) || name.Equals("Identity", StringComparison.OrdinalIgnoreCase)) ? "alias" : name);
                    return next;
                case JsonArray array:
                    return new JsonArray([.. array.Select(item => Node(item, property))]);
                case JsonValue value when value.TryGetValue<string>(out var text):
                    return JsonValue.Create(Said(text, property));
                default:
                    return node?.DeepClone();
            }
        }

        /// <summary>
        /// The label of the person or device a name belongs to, by the ID beside it (<c>principalId</c> and <c>principalDisplayName</c>).
        /// It is right where two accounts have one name, and it catches a name that isn't looked for in texts.
        /// </summary>
        private string Named(JsonObject o, string property)
        {
            string id;
            if (property.EndsWith("displayName", StringComparison.OrdinalIgnoreCase))
            {
                var whose = property[..^"displayName".Length];
                id = whose.Length > 0 ? Value(o, whose + "Id") : Value(o, "userId") ?? Value(o, "id");
                if (id is { Length: > 0 } && whose.Length > 0 && string.Equals(Value(o, whose + "Type"), "User", StringComparison.OrdinalIgnoreCase)) return Label(people, id, "User");
            }
            else if (property.Equals("description", StringComparison.OrdinalIgnoreCase))
            {
                id = Value(o, "userId"); // An approver in a role's settings.
            }
            else
            {
                return null;
            }
            return id is null ? null : people.GetValueOrDefault(id) ?? devices.GetValueOrDefault(id);
        }

        private string Said(string text, string property)
        {
            if (property is not null && text.Length > 0)
            {
                if (PhoneProperty.IsMatch(property) && text.Count(char.IsAsciiDigit) >= 6 && !Guid.TryParse(text, out _)) return Phone;
                if (AccountProperties.Contains(property) && (accounts.TryGetValue(text, out var account) || (!property.Equals("identity", StringComparison.OrdinalIgnoreCase) && singles.TryGetValue(text, out account))) && !IsScope(text)) return account;
                if (PersonProperties.Contains(property) && !Guid.TryParse(text, out _) && !text.StartsWith("Microsoft", StringComparison.OrdinalIgnoreCase)
                    && !string.Equals(text, "System", StringComparison.OrdinalIgnoreCase) && !string.Equals(text, "Azure AD", StringComparison.OrdinalIgnoreCase))
                {
                    var found = Text(text);
                    return found != text ? found : Person(text);
                }
            }
            return Text(text);
        }

        /// <summary>Keeps the allowed properties of a user or device, and the IDs of whom it belongs to.</summary>
        private static void Reduce(JsonObject o, HashSet<string> keeps, string label, bool person)
        {
            foreach (var name in o.Select(p => p.Key).Where(name => !keeps.Contains(name)).ToList())
            {
                if (name is "manager" or "registeredOwners")
                {
                    o[name] = Ids(o[name]);
                    continue;
                }
                o.Remove(name);
            }
            o["displayName"] = label;
            if (person) o["userPrincipalName"] = label.ToLowerInvariant().Replace(' ', '-') + Domain;
        }

        private static JsonNode Ids(JsonNode node) => node switch
        {
            JsonArray array => new JsonArray([.. array.Select(Ids)]),
            JsonObject o when Value(o, "id") is { } id => new JsonObject { ["id"] = id },
            _ => null,
        };

        private string Address(string address)
        {
            if (kept.Contains(address) || address.EndsWith(Domain, StringComparison.OrdinalIgnoreCase)) return address;
            if (addresses.TryGetValue(address, out var known)) return known;
            return addresses[address] = $"address-{++unknownAddresses}{Domain}";
        }

        /// <summary>A word that says who a setting is for, and no account's name.</summary>
        private static bool IsScope(string text) => text.Equals("All", StringComparison.OrdinalIgnoreCase) || text.Equals("None", StringComparison.OrdinalIgnoreCase);

        /// <summary>A shared mailbox or a room: no guest, sign-in blocked, and no first name, last name or license.</summary>
        private static bool LooksShared(JsonObject user) =>
            !string.Equals(Value(user, "userType"), "Guest", StringComparison.OrdinalIgnoreCase) && user["accountEnabled"] is JsonValue enabled && enabled.TryGetValue<bool>(out var on) && !on
            && string.IsNullOrEmpty(Value(user, "givenName")) && string.IsNullOrEmpty(Value(user, "surname")) && user["assignedLicenses"] is JsonArray { Count: 0 };

        private string Account(string account) => accounts.GetValueOrDefault(account, account);

        private string Person(string name) =>
            strangers.TryGetValue(name, out var known) ? known : strangers[name] = $"Person {strangers.Count + 1}";

        private string Names(string text)
        {
            StringBuilder output = null;
            var copied = 0;
            foreach (Match word in WordPattern.Matches(text))
            {
                if (word.Index < copied || !names.TryGetValue(word.Value, out var list)) continue;
                foreach (var (name, offset, label) in list)
                {
                    var start = word.Index - offset;
                    var end = start + name.Length;
                    if (start < copied || end > text.Length || string.Compare(text, start, name, 0, name.Length, StringComparison.OrdinalIgnoreCase) != 0) continue;
                    if (end < text.Length && char.IsLetterOrDigit(name[^1]) && char.IsLetterOrDigit(text[end])) continue;
                    output ??= new StringBuilder(text.Length);
                    output.Append(text, copied, start - copied).Append(label);
                    copied = end;
                    break;
                }
            }
            return output is null ? text : output.Append(text, copied, text.Length - copied).ToString();
        }

        private static string Label(Dictionary<string, string> labels, string id, string kind) =>
            labels.TryGetValue(id, out var label) ? label : labels[id] = $"{kind} {labels.Count + 1}";

        /// <summary>A user, or an identity of whatever kind that says who the "user" of something is (<c>createdBy.user</c>).</summary>
        private static bool IsPerson(JsonObject o, string property) =>
            (string.Equals(property, "user", StringComparison.OrdinalIgnoreCase) && Value(o, "displayName") is not null)
            || (Value(o, "@odata.type") is { } type ? type.EndsWith("microsoft.graph.user", StringComparison.OrdinalIgnoreCase) || type.EndsWith("microsoft.graph.userIdentity", StringComparison.OrdinalIgnoreCase)
                : Value(o, "userPrincipalName")?.Contains('@', StringComparison.Ordinal) == true);

        private static bool IsDevice(JsonObject o, string property) =>
            Value(o, "@odata.type") is { } type ? type.EndsWith("microsoft.graph.device", StringComparison.OrdinalIgnoreCase)
            : string.Equals(property, "device", StringComparison.OrdinalIgnoreCase) && Value(o, "displayName") is not null && Value(o, "id") is not null;

        private static string Value(JsonObject o, string property) =>
            o.TryGetPropertyValue(property, out var node) && node is JsonValue value && value.TryGetValue<string>(out var text) ? text : null;
    }
}
