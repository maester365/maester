using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Maester.Engine.Backup.Share
{
    /// <summary>What happens to users and devices when a backup is locked into a shared report.</summary>
    public enum MtSharePeople
    {
        /// <summary>They are left out, and people named in other objects are replaced.</summary>
        Exclude,

        /// <summary>They are included with their names and contact details replaced.</summary>
        Redact,

        /// <summary>The backup is included as it is.</summary>
        Include,
    }

    /// <summary>
    /// Copies one snapshot out of a store as the <c>configuration</c> of a <c>.maestershare</c> file, which Maester Pro shows
    /// beside the report: <c>{ choice, manifest, objects }</c>, where objects holds each object file's text by its SHA-256.
    /// Protect-MtReport encrypts it. The shape is Maester Pro's, so change both together.
    /// </summary>
    public static class MtBackupShare
    {
        // What the manifest of a share says. Anything else a manifest holds stays behind.
        private static readonly string[] ManifestProperties =
        {
            "formatVersion", "snapshotId", "tenantId", "startedAt", "completedAt", "maesterVersion", "status", "continuedAt",
        };

        // Maester Pro reads objects with this depth limit; a deeper one is a gap there and here.
        private static readonly JsonDocumentOptions ReadOptions = new JsonDocumentOptions { MaxDepth = 64 };

        private static readonly JsonSerializerOptions WriteOptions = new JsonSerializerOptions { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

        /// <summary>
        /// The snapshot of a tenant to share: the newest complete or partial one that did not leave out a type that another
        /// snapshot has, so that a small backup made today does not replace last night's whole one. Null when there is none.
        /// </summary>
        public static string FindSnapshot(MtBackupStore store, string tenantId)
        {
            if (store == null) throw new ArgumentNullException(nameof(store));
            var usable = new List<(string Id, HashSet<string> Skipped)>();
            var read = new HashSet<string>(StringComparer.Ordinal);
            foreach (var snapshot in store.ListSnapshots(tenantId).Reverse().Where(s => IsUsable(s.Status)))
            {
                var skipped = new HashSet<string>(StringComparer.Ordinal);
                foreach (var type in Objects(ReadManifest(store, snapshot.SnapshotId)["types"]))
                {
                    string status = Text(type, "status");
                    // Read without the users synced from on-premises: as good as skipped when another snapshot has them all.
                    if (Text(type, "scope") == "cloudOnly") skipped.Add(Text(type, "type"));
                    else if (IsUsable(status)) read.Add(Text(type, "type"));
                    else if (status == "skipped") skipped.Add(Text(type, "type"));
                }
                usable.Add((snapshot.SnapshotId, skipped));
            }
            var whole = usable.FirstOrDefault(s => !s.Skipped.Overlaps(read));
            return whole.Id ?? usable.FirstOrDefault().Id;
        }

        /// <summary>
        /// Whom the snapshot doesn't know all of: <c>users</c>, <c>devices</c>, both or neither. People and devices are found
        /// by the names the snapshot has of them, so one it doesn't know stays readable in the other objects.
        /// </summary>
        public static string[] NotAllKnown(MtBackupStore store, string snapshotId)
        {
            if (store == null) throw new ArgumentNullException(nameof(store));
            var types = Objects(ReadManifest(store, snapshotId)["types"]).ToList();
            bool AllKnown(string name) => types.Any(type => Text(type, "type") == name && Text(type, "status") == "complete" && Text(type, "scope") != "cloudOnly"
                && Objects(type["objects"]).All(entry => ReadObject(store, Text(entry, "sha256")) != null));
            var missing = new List<string>();
            if (!AllKnown(MtPeopleRedactor.User)) missing.Add("users");
            if (!AllKnown(MtPeopleRedactor.Device)) missing.Add("devices");
            return missing.ToArray();
        }

        /// <summary>The snapshot as the JSON of a share's <c>configuration</c>.</summary>
        public static string ToJson(MtBackupStore store, string snapshotId, MtSharePeople people)
        {
            if (store == null) throw new ArgumentNullException(nameof(store));
            var manifest = ReadManifest(store, snapshotId);
            JsonObject Read(string sha256) => ReadObject(store, sha256)?.Document;
            var redactor = people == MtSharePeople.Include
                ? null
                : MtPeopleRedactor.For(MtBackupStore.EnumerateManifestObjects(manifest.Deserialize<JsonElement>()).ToList(), Read);
            string Said(string text) => redactor == null ? text : redactor.Text(text);

            var gaps = new List<(string Type, JsonObject Gap)>();
            void AddGap(string type, string key, string reason, string detail) =>
                gaps.Add((type, new JsonObject { ["type"] = type, ["key"] = Said(key), ["reason"] = reason, ["detail"] = Said(detail) }));
            foreach (var gap in Objects(manifest["gaps"]))
            {
                AddGap(Text(gap, "type"), Text(gap, "key"), Text(gap, "reason"), Text(gap, "detail"));
            }

            var types = new JsonArray();
            var files = new SortedDictionary<string, string>(StringComparer.Ordinal);
            foreach (var type in Objects(manifest["types"]))
            {
                string name = Text(type, "type");
                if (people == MtSharePeople.Exclude && MtPeopleRedactor.IsPeople(name))
                {
                    types.Add(new JsonObject { ["type"] = name, ["status"] = "notShared", ["count"] = 0, ["objects"] = new JsonArray() });
                    gaps.RemoveAll(gap => gap.Type == name);
                    continue;
                }

                var entries = new JsonArray();
                foreach (var entry in Objects(type["objects"]))
                {
                    string key = Text(entry, "key") ?? string.Empty;
                    if (ReadObject(store, Text(entry, "sha256")) is not var (document, text))
                    {
                        AddGap(name, key, "unreadable", "The backup's file for this object could not be read when it was shared.");
                        continue;
                    }

                    string sha256 = Text(entry, "sha256");
                    string objectName = Text(entry, "name");
                    string contentHash = Text(entry, "contentHash") ?? sha256;
                    if (redactor != null)
                    {
                        redactor.Envelope(name, document);
                        text = document.ToJsonString(WriteOptions);
                        sha256 = MtBackupJson.Sha256Hex(text);
                        var header = (JsonObject)document["$maester"];
                        objectName = Text(header, "name");
                        contentHash = Text(header, "contentHash");
                        key = redactor.Text(key);
                    }
                    files[sha256] = text;
                    entries.Add(new JsonObject { ["key"] = key, ["name"] = objectName, ["sha256"] = sha256, ["contentHash"] = contentHash });
                }
                types.Add(new JsonObject { ["type"] = name, ["status"] = Text(type, "status"), ["count"] = entries.Count, ["objects"] = entries });
            }

            var shared = new JsonObject();
            foreach (string property in ManifestProperties)
            {
                if (manifest[property] is { } value) shared[property] = value.DeepClone();
            }
            shared["types"] = types;
            shared["gaps"] = new JsonArray(gaps.Select(gap => (JsonNode)gap.Gap).ToArray());

            var objects = new JsonObject();
            foreach (var file in files) objects[file.Key] = file.Value;
            string choice = people switch
            {
                MtSharePeople.Exclude => "withoutPeople",
                MtSharePeople.Redact => "redacted",
                MtSharePeople.Include => "everything",
                _ => throw new ArgumentOutOfRangeException(nameof(people)),
            };
            return new JsonObject { ["choice"] = choice, ["manifest"] = shared, ["objects"] = objects }.ToJsonString(WriteOptions);
        }

        /// <summary>A type or snapshot whose objects are there to show.</summary>
        private static bool IsUsable(string status) => status == "complete" || status == "partial";

        private static JsonObject ReadManifest(MtBackupStore store, string snapshotId)
        {
            return JsonNode.Parse(store.ReadManifest(snapshotId)) as JsonObject
                ?? throw new InvalidDataException("The manifest of snapshot " + snapshotId + " is not a JSON object.");
        }

        /// <summary>An object file, parsed and as it is, or null when it is missing or is no object file.</summary>
        private static (JsonObject Document, string Text)? ReadObject(MtBackupStore store, string sha256)
        {
            try
            {
                string text = store.ReadObject(sha256);
                return JsonNode.Parse(text, null, ReadOptions) is JsonObject document && document["$maester"] is JsonObject header
                    && Text(header, "type") != null && Text(header, "contentHash") != null
                    ? (document, text)
                    : null;
            }
            catch (Exception ex) when (ex is IOException || ex is JsonException || ex is ArgumentException || ex is InvalidOperationException)
            {
                return null;
            }
        }

        private static IEnumerable<JsonObject> Objects(JsonNode node) => (node as JsonArray ?? new JsonArray()).OfType<JsonObject>();

        private static string Text(JsonObject o, string property) =>
            o[property] is JsonValue value && value.TryGetValue(out string text) ? text : null;
    }
}
