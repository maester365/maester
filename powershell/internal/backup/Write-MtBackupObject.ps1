function Write-MtBackupObject {
    <#
    .SYNOPSIS
    Internal: Writes one object envelope to the backup store and returns its reference.

    .DESCRIPTION
    The seam to store.WriteObject(type, apiVersion, source, key, name, objectJson, volatileProperties). The engine
    canonicalizes the JSON, computes contentHash without the volatile properties and writes the envelope once, under
    the SHA-256 of its bytes. Returns an object with Key, Name, Sha256 and ContentHash.

    .EXAMPLE
    Write-MtBackupObject -Store $store -Type 'entra/named-location-policy' -ApiVersion 'v1.0' -Source '/identity/conditionalAccess/namedLocations' -Key $id -Name $name -ObjectJson $json

    Writes the named location and returns its Sha256 and ContentHash.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The catalogue type, such as entra/conditional-access-policy.
        [Parameter(Mandatory)]
        [string] $Type,

        # The Graph API version the object was read from.
        [Parameter(Mandatory)]
        [string] $ApiVersion,

        # The path the object was read from.
        [Parameter(Mandatory)]
        [string] $Source,

        # The value of the type's key property; empty for a singleton.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Key,

        # The name shown to people.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Name,

        # The object as JSON text, children merged under their property.
        [Parameter(Mandatory)]
        [string] $ObjectJson,

        # Properties (names or dotted paths through objects) left out of contentHash.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]] $VolatileProperty
    )

    [string[]] $volatile = if ($VolatileProperty) { $VolatileProperty } else { @() }
    return $Store.WriteObject($Type, $ApiVersion, $Source, $Key, $Name, $ObjectJson, $volatile)
}
