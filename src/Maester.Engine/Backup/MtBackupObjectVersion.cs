namespace Maester.Engine.Backup
{
    /// <summary>
    /// One version of an object: a run of consecutive snapshots that hold it with the same content hash. Built by
    /// <see cref="MtBackupHistory.GetHistory"/>.
    /// </summary>
    public sealed class MtBackupObjectVersion
    {
        /// <summary>Position in the history, from 1 (the oldest version).</summary>
        public int Version { get; set; }

        /// <summary>The content hash (SHA-256 of the canonical object without its volatile properties) all its snapshots share.</summary>
        public string ContentHash { get; set; }

        /// <summary>Name of the object in the version's last snapshot.</summary>
        public string Name { get; set; }

        /// <summary>The first snapshot that holds this version.</summary>
        public string FirstSnapshotId { get; set; }

        /// <summary>The last snapshot that holds this version.</summary>
        public string LastSnapshotId { get; set; }

        /// <summary>How many snapshots hold this version.</summary>
        public int SnapshotCount { get; set; }

        /// <summary>
        /// The snapshots of the version, oldest first. A snapshot that did not read the object's type falls inside a
        /// version without ending it and is not listed here.
        /// </summary>
        public string[] SnapshotIds { get; set; }

        /// <summary>Envelope SHA-256 in <see cref="FirstSnapshotId"/>.</summary>
        public string FirstSha256 { get; set; }

        /// <summary>
        /// Envelope SHA-256 in <see cref="LastSnapshotId"/>. It differs from <see cref="FirstSha256"/> when only
        /// volatile properties (such as <c>modifiedDateTime</c>) changed inside the version.
        /// </summary>
        public string LastSha256 { get; set; }

        /// <summary>
        /// <c>Added</c> for the first version and for a version that follows a removal; <c>Changed</c> otherwise.
        /// </summary>
        public MtBackupChangeKind Change { get; set; }

        /// <summary>
        /// For a Changed version: the JSON paths that differ from the version before it, as
        /// <see cref="MtBackupChange.Paths"/>. Empty for an Added version.
        /// </summary>
        public string[] Paths { get; set; }

        /// <summary>
        /// The first snapshot after <see cref="LastSnapshotId"/> that read the object's type in full and did not hold
        /// the object: where it was removed. Null when the object is still in the latest snapshot that read its type,
        /// or when the next version follows straight on.
        /// </summary>
        public string RemovedInSnapshotId { get; set; }
    }

    /// <summary>The versions of one object across the snapshots of one tenant.</summary>
    public sealed class MtBackupObjectHistory
    {
        /// <summary>Tenant ID (lowercase GUID).</summary>
        public string TenantId { get; set; }

        /// <summary>Catalogue type.</summary>
        public string Type { get; set; }

        /// <summary>Object key; empty for a singleton.</summary>
        public string Key { get; set; }

        /// <summary>Name in the newest snapshot that holds the object.</summary>
        public string Name { get; set; }

        /// <summary>The versions, oldest first. Empty when no snapshot holds the object.</summary>
        public MtBackupObjectVersion[] Versions { get; set; }

        /// <summary>
        /// Snapshots of the tenant that did not read the type in full (its status was not <c>complete</c> or
        /// <c>partial</c>, or the manifest does not list it), or read it in another <c>scope</c> than the snapshot that
        /// last held the object and did not hold it, oldest first. The object's state there is not known.
        /// </summary>
        public string[] UnreadSnapshotIds { get; set; }

        /// <summary>How many snapshots of the tenant were read (up to the snapshot the history was asked for).</summary>
        public int SnapshotCount { get; set; }
    }

    /// <summary>
    /// One line of an object's pretty-printed JSON and the snapshot where it last changed. Built by
    /// <see cref="MtBackupHistory.Blame"/>.
    /// </summary>
    public sealed class MtBackupBlameLine
    {
        /// <summary>Line number, from 1.</summary>
        public int LineNumber { get; set; }

        /// <summary>The line's text, with its indent and without the line break.</summary>
        public string Text { get; set; }

        /// <summary>The version that gave the line its current text (<see cref="MtBackupObjectVersion.Version"/>).</summary>
        public int Version { get; set; }

        /// <summary>The first snapshot of that version: the snapshot where the line last changed.</summary>
        public string SnapshotId { get; set; }
    }
}
