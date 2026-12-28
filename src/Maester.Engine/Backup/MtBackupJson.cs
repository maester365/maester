using System;
using System.Collections.Generic;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Maester.Engine.Backup
{
    /// <summary>
    /// Canonical JSON for the backup store: the same configuration always produces the same bytes, so
    /// its SHA-256 can address it and an unchanged object is stored once.
    /// </summary>
    /// <remarks>
    /// <para>The canonical form is: UTF-8 without a byte order mark, LF line endings, 2-space indent, a
    /// final newline, object keys sorted by ordinal (UTF-16 code unit) comparison at every level, array
    /// order kept except for the arrays named in <c>sortedArrayPaths</c>.</para>
    /// <para>Numbers are written as the exact token text of the input and never parsed into a double, so
    /// <c>1.0</c>, <c>1e3</c> and 64-bit ids round-trip unchanged.</para>
    /// <para>Strings are escaped with the minimal JSON rules of RFC 8785 (JCS): <c>"</c> and <c>\</c>,
    /// <c>\b \f \n \r \t</c>, other control characters as <c>\u00xx</c>; every other character,
    /// non-ASCII included, is written as itself. The writer is our own rather than Utf8JsonWriter:
    /// Utf8JsonWriter on .NET 8 uses the platform's line ending and its encoders (even
    /// JavaScriptEncoder.UnsafeRelaxedJsonEscaping) escape some characters differently between
    /// runtime versions, either of which would change an object's hash between machines.</para>
    /// <para>A document with a duplicate property name is rejected: its canonical form is ambiguous.</para>
    /// </remarks>
    public static class MtBackupJson
    {
        // Every pattern in the backup code is anchored and linear; the timeout only bounds the worst case.
        internal static readonly TimeSpan RegexTimeout = TimeSpan.FromSeconds(1);

        /// <summary>Value that replaces a redacted property.</summary>
        public const string RedactedValue = "[redacted]";

        internal static readonly JsonDocumentOptions ReadOptions = new JsonDocumentOptions
        {
            AllowTrailingCommas = false,
            CommentHandling = JsonCommentHandling.Disallow,
            MaxDepth = 256,
        };

        /// <summary>Returns the canonical form of a JSON document.</summary>
        /// <param name="json">Any JSON value.</param>
        /// <param name="sortedArrayPaths">
        /// Properties whose arrays of strings are sorted by ordinal comparison (the <c>"ids": true</c>
        /// children of the catalogue). Each entry is a top-level property name, or a dotted path of
        /// property names through nested objects (<c>a.b</c>). An array that holds anything other than
        /// strings is left in its order. Null or empty: no array is sorted.
        /// </param>
        public static string Canonicalize(string json, string[] sortedArrayPaths = null)
        {
            using (var doc = Parse(json))
            {
                var sb = new StringBuilder();
                var sortPaths = BuildPathSet(sortedArrayPaths);
                WriteValue(sb, doc.RootElement, 0, sortPaths, string.Empty, null, null);
                sb.Append('\n');
                return sb.ToString();
            }
        }

        /// <summary>
        /// SHA-256 (lowercase hex) of the canonical JSON of an object with its volatile properties
        /// removed. Two objects that differ only in volatile properties have the same content hash.
        /// </summary>
        /// <param name="objectJson">The API's object.</param>
        /// <param name="volatileProperties">Property names or dotted paths through objects (such as <c>scheduleInfo.startDateTime</c>) to leave out (case-insensitive). Null: none.</param>
        public static string ContentHash(string objectJson, string[] volatileProperties)
        {
            return Sha256Hex(CanonicalizeWithout(objectJson, volatileProperties));
        }

        /// <summary>
        /// Replaces the value of every property with one of the given names, at any depth (in nested objects
        /// and in objects inside arrays), with the string <c>"[redacted]"</c>. Names compare case-insensitively.
        /// A property whose value is null is left null, so a report can still tell set from not set.
        /// Returns canonical JSON.
        /// </summary>
        public static string Redact(string objectJson, string[] propertyNames)
        {
            using (var doc = Parse(objectJson))
            {
                var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                if (propertyNames != null)
                {
                    foreach (var n in propertyNames) { if (!string.IsNullOrEmpty(n)) names.Add(n); }
                }
                var sb = new StringBuilder();
                WriteValue(sb, doc.RootElement, 0, null, string.Empty, null, names.Count == 0 ? null : names);
                sb.Append('\n');
                return sb.ToString();
            }
        }

        /// <summary>Lowercase hex SHA-256 of the UTF-8 bytes of a string.</summary>
        internal static string Sha256Hex(string text)
        {
            return Sha256Hex(Encoding.UTF8.GetBytes(text));
        }

        internal static string Sha256Hex(byte[] bytes)
        {
            byte[] hash = SHA256.HashData(bytes);
            return Convert.ToHexString(hash).ToLowerInvariant();
        }

        /// <summary>Canonical JSON with the given properties (names or dotted paths through objects) removed.</summary>
        internal static string CanonicalizeWithout(string json, string[] topLevelProperties)
        {
            using (var doc = Parse(json))
            {
                HashSet<string> skip = null;
                if (topLevelProperties != null && topLevelProperties.Length > 0)
                {
                    skip = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                    foreach (var p in topLevelProperties) { if (!string.IsNullOrEmpty(p)) skip.Add(p); }
                }
                var sb = new StringBuilder();
                WriteValue(sb, doc.RootElement, 0, null, string.Empty, skip, null);
                sb.Append('\n');
                return sb.ToString();
            }
        }

        internal static JsonDocument Parse(string json)
        {
            if (json == null) throw new ArgumentNullException(nameof(json));
            try
            {
                return JsonDocument.Parse(json, ReadOptions);
            }
            catch (JsonException ex)
            {
                throw new FormatException("The text is not valid JSON: " + ex.Message, ex);
            }
        }

        /// <summary>Writes an element canonically into a builder (no final newline).</summary>
        internal static void WriteElement(StringBuilder sb, JsonElement element, int depth)
        {
            WriteValue(sb, element, depth, null, string.Empty, null, null);
        }

        private static HashSet<string> BuildPathSet(string[] paths)
        {
            if (paths == null || paths.Length == 0) return null;
            var set = new HashSet<string>(StringComparer.Ordinal);
            foreach (var p in paths) { if (!string.IsNullOrEmpty(p)) set.Add(p); }
            return set.Count == 0 ? null : set;
        }

        // path is the dotted path of property names from the root, used only for sortedArrayPaths; it is
        // null once the walk is inside an array (sorted paths go through objects only).
        // skipTopLevel: dotted property paths from the root (such as "modifiedDateTime" or
        // "scheduleInfo.startDateTime") left out; paths go through objects only, never into arrays. redact: property names to redact.
        private static void WriteValue(StringBuilder sb, JsonElement e, int depth, HashSet<string> sortPaths,
            string path, HashSet<string> skipTopLevel, HashSet<string> redact)
        {
            switch (e.ValueKind)
            {
                case JsonValueKind.Object:
                    WriteObject(sb, e, depth, sortPaths, path, skipTopLevel, redact);
                    break;
                case JsonValueKind.Array:
                    WriteArray(sb, e, depth, sortPaths, path, redact);
                    break;
                case JsonValueKind.String:
                    string text;
                    try
                    {
                        text = e.GetString();
                    }
                    catch (InvalidOperationException ex)
                    {
                        // An escaped lone surrogate (such as "\ud800") has no UTF-8 form.
                        throw new FormatException("The JSON holds a string that is not valid Unicode: " + ex.Message, ex);
                    }
                    WriteString(sb, text);
                    break;
                case JsonValueKind.Number:
                    // The raw token text: never reparsed, so precision and spelling are kept.
                    sb.Append(e.GetRawText());
                    break;
                case JsonValueKind.True:
                    sb.Append("true");
                    break;
                case JsonValueKind.False:
                    sb.Append("false");
                    break;
                case JsonValueKind.Null:
                    sb.Append("null");
                    break;
                default:
                    throw new FormatException("Unsupported JSON value kind: " + e.ValueKind);
            }
        }

        private static void WriteObject(StringBuilder sb, JsonElement e, int depth, HashSet<string> sortPaths,
            string path, HashSet<string> skip, HashSet<string> redact)
        {
            var props = new List<JsonProperty>();
            var seen = new HashSet<string>(StringComparer.Ordinal);
            foreach (var p in e.EnumerateObject())
            {
                if (!seen.Add(p.Name)) throw new FormatException("Duplicate JSON property name: " + p.Name);
                if (skip != null && path != null && skip.Contains(path.Length == 0 ? p.Name : path + "." + p.Name)) continue;
                props.Add(p);
            }
            if (props.Count == 0) { sb.Append("{}"); return; }
            props.Sort((a, b) => string.CompareOrdinal(a.Name, b.Name));

            sb.Append('{').Append('\n');
            for (int i = 0; i < props.Count; i++)
            {
                var p = props[i];
                Indent(sb, depth + 1);
                WriteString(sb, p.Name);
                sb.Append(": ");
                if (redact != null && redact.Contains(p.Name) && p.Value.ValueKind != JsonValueKind.Null)
                {
                    WriteString(sb, RedactedValue);
                }
                else
                {
                    string childPath = path == null ? null : (path.Length == 0 ? p.Name : path + "." + p.Name);
                    WriteValue(sb, p.Value, depth + 1, sortPaths, childPath, skip, redact);
                }
                if (i < props.Count - 1) sb.Append(',');
                sb.Append('\n');
            }
            Indent(sb, depth);
            sb.Append('}');
        }

        private static void WriteArray(StringBuilder sb, JsonElement e, int depth, HashSet<string> sortPaths,
            string path, HashSet<string> redact)
        {
            var items = new List<JsonElement>();
            foreach (var item in e.EnumerateArray()) items.Add(item);
            if (items.Count == 0) { sb.Append("[]"); return; }

            if (sortPaths != null && path != null && sortPaths.Contains(path) && items.TrueForAll(x => x.ValueKind == JsonValueKind.String))
            {
                var strings = items.ConvertAll(x => x.GetString());
                strings.Sort(string.CompareOrdinal);
                sb.Append('[').Append('\n');
                for (int i = 0; i < strings.Count; i++)
                {
                    Indent(sb, depth + 1);
                    WriteString(sb, strings[i]);
                    if (i < strings.Count - 1) sb.Append(',');
                    sb.Append('\n');
                }
                Indent(sb, depth);
                sb.Append(']');
                return;
            }

            sb.Append('[').Append('\n');
            for (int i = 0; i < items.Count; i++)
            {
                Indent(sb, depth + 1);
                WriteValue(sb, items[i], depth + 1, sortPaths, null, null, redact);
                if (i < items.Count - 1) sb.Append(',');
                sb.Append('\n');
            }
            Indent(sb, depth);
            sb.Append(']');
        }

        private static void Indent(StringBuilder sb, int depth)
        {
            sb.Append(' ', depth * 2);
        }

        /// <summary>Writes a JSON string with the RFC 8785 escaping rules.</summary>
        internal static void WriteString(StringBuilder sb, string s)
        {
            sb.Append('"');
            bool pairWritten = false;
            for (int i = 0; i < s.Length; i++)
            {
                // The low half of a surrogate pair was written with its high half.
                if (pairWritten) { pairWritten = false; continue; }
                char c = s[i];
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\b': sb.Append("\\b"); break;
                    case '\f': sb.Append("\\f"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 0x20)
                        {
                            sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                        }
                        else if (char.IsSurrogate(c))
                        {
                            // A valid pair is written as itself; a lone surrogate cannot be encoded in UTF-8,
                            // so it is escaped to keep the text valid.
                            if (char.IsHighSurrogate(c) && i + 1 < s.Length && char.IsLowSurrogate(s[i + 1]))
                            {
                                sb.Append(c).Append(s[i + 1]);
                                pairWritten = true;
                            }
                            else
                            {
                                sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                            }
                        }
                        else
                        {
                            sb.Append(c);
                        }
                        break;
                }
            }
            sb.Append('"');
        }
    }
}
