function ConvertTo-MtBackupJson {
    <#
    .SYNOPSIS
    Internal: Writes a backup value (from ConvertTo-MtBackupValue) as compact JSON text for the engine.

    .DESCRIPTION
    The engine canonicalizes what it is given (sorted keys, indentation, final newline), so this only has to be
    complete and stable: -Depth 100 so a deeply nested policy is never cut off.

    .EXAMPLE
    ConvertTo-MtBackupJson -InputObject ([ordered]@{ id = 'x' })

    Returns {"id":"x"}.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The value to write.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $InputObject
    )

    return ConvertTo-Json -InputObject $InputObject -Depth 100 -Compress
}
