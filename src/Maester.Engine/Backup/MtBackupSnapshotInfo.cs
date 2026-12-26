using System;

namespace Maester.Engine.Backup
{
    /// <summary>One snapshot in the store, read from its manifest.</summary>
    public sealed class MtBackupSnapshotInfo
    {
        /// <summary><c>yyyyMMddTHHmmssZ_&lt;tenantId&gt;</c>.</summary>
        public string SnapshotId { get; set; }

        /// <summary>Tenant ID (lowercase GUID).</summary>
        public string TenantId { get; set; }

        /// <summary>UTC time taken from the snapshot ID.</summary>
        public DateTime Timestamp { get; set; }

        /// <summary>Manifest <c>status</c>: <c>complete</c> or <c>partial</c>; <c>invalid</c> when the manifest cannot be read.</summary>
        public string Status { get; set; }

        /// <summary>Manifest <c>startedAt</c>, as written.</summary>
        public string StartedAt { get; set; }

        /// <summary>Manifest <c>completedAt</c>, as written.</summary>
        public string CompletedAt { get; set; }

        /// <summary>Manifest <c>maesterVersion</c>.</summary>
        public string MaesterVersion { get; set; }

        /// <summary>Number of types in the manifest.</summary>
        public int TypeCount { get; set; }

        /// <summary>Number of objects listed across all types.</summary>
        public int ObjectCount { get; set; }

        /// <summary>Number of gaps.</summary>
        public int GapCount { get; set; }

        /// <summary>Full path of the manifest file.</summary>
        public string Path { get; set; }
    }
}
