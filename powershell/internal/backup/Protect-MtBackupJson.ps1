function Protect-MtBackupJson {
    <#
    .SYNOPSIS
    Internal: Replaces the values of the named properties, at any depth, with "[redacted]".

    .DESCRIPTION
    The seam to MtBackupJson.Redact(string objectJson, string[] propertyNames). Called before an object is written,
    so a redacted value never reaches the store or its hash. With no property names the JSON is returned unchanged.

    .EXAMPLE
    Protect-MtBackupJson -Json $json -PropertyName 'secretText'

    Returns the JSON with every secretText value replaced.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The object as JSON text.
        [Parameter(Mandatory)]
        [string] $Json,

        # The property names whose values are replaced.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]] $PropertyName
    )

    if (-not $PropertyName -or $PropertyName.Count -eq 0) { return $Json }
    Assert-MtBackupEngine
    return [Maester.Engine.Backup.MtBackupJson]::Redact($Json, [string[]]$PropertyName)
}
