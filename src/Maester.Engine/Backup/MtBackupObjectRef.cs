namespace Maester.Engine.Backup
{
    /// <summary>An object written to the store: what a manifest lists for it.</summary>
    public sealed class MtBackupObjectRef
    {
        /// <summary>Catalogue type of the object, such as <c>entra/conditional-access-policy</c>.</summary>
        public string Type { get; set; }

        /// <summary>Value of the catalogue's key property; empty for a singleton.</summary>
        public string Key { get; set; }

        /// <summary>Name shown to people.</summary>
        public string Name { get; set; }

        /// <summary>SHA-256 of the envelope's bytes: the object file's name.</summary>
        public string Sha256 { get; set; }

        /// <summary>SHA-256 of the canonical object without its volatile properties.</summary>
        public string ContentHash { get; set; }

        /// <summary>True when the file was written by this call; false when the store already held it.</summary>
        public bool Written { get; set; }
    }
}
