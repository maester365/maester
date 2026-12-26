namespace Maester.Engine.Backup
{
    /// <summary>How an object differs between two snapshots.</summary>
    public enum MtBackupChangeKind
    {
        /// <summary>In the later snapshot only.</summary>
        Added,

        /// <summary>In the earlier snapshot only.</summary>
        Removed,

        /// <summary>In both, with a different content hash.</summary>
        Changed,

        /// <summary>
        /// A type whose objects were not compared, because it was not read in full (complete or partial) in
        /// both snapshots. One row per type: <see cref="MtBackupChange.Key"/> is empty and
        /// <see cref="MtBackupChange.FromStatus"/> and <see cref="MtBackupChange.ToStatus"/> say why.
        /// </summary>
        NotCompared,
    }

    /// <summary>One difference found by <see cref="MtBackupDiff.Compare"/>.</summary>
    public sealed class MtBackupChange
    {
        /// <summary>Catalogue type.</summary>
        public string Type { get; set; }

        /// <summary>Object key; empty for a singleton.</summary>
        public string Key { get; set; }

        /// <summary>Name in the later snapshot (the earlier one for a removed object).</summary>
        public string Name { get; set; }

        /// <summary>Added, Removed, Changed or NotCompared.</summary>
        public MtBackupChangeKind Change { get; set; }

        /// <summary>
        /// For Changed: the JSON paths of the values that differ, in ordinal order, such as
        /// <c>conditions.users.includeUsers[2]</c>. Empty for Added and Removed.
        /// </summary>
        public string[] Paths { get; set; }

        /// <summary>
        /// The type's status in the earlier snapshot's manifest (<c>complete</c>, <c>partial</c>, <c>failed</c>,
        /// <c>forbidden</c>, <c>notLicensed</c> or <c>skipped</c>), or <c>absent</c> when the manifest does not list the type.
        /// </summary>
        public string FromStatus { get; set; }

        /// <summary>The type's status in the later snapshot's manifest, as <see cref="FromStatus"/>.</summary>
        public string ToStatus { get; set; }

        /// <summary>
        /// For NotCompared: the two statuses, such as <c>complete &#8594; forbidden</c>. Null for the other kinds.
        /// </summary>
        public string Detail { get; set; }

        /// <summary>Envelope SHA-256 in the earlier snapshot; null for Added.</summary>
        public string FromSha256 { get; set; }

        /// <summary>Envelope SHA-256 in the later snapshot; null for Removed.</summary>
        public string ToSha256 { get; set; }
    }
}
