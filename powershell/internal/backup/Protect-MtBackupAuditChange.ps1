function Protect-MtBackupAuditChange {
    <#
    .SYNOPSIS
    Internal: Replaces the values an audit change holds for properties the backup catalogue redacts with "[redacted]".

    .DESCRIPTION
    A backup redacts some properties of a type (passwords, pre-shared keys, client secrets) before it writes the
    object. The audit history holds old and new values of the same properties, so it redacts them the same way: a
    changed property whose path names a redacted property has its old and new values replaced, and a whole object
    before and after goes through Protect-MtBackupJson. Names are compared without case. The change is changed in place.

    .EXAMPLE
    Protect-MtBackupAuditChange -Change $change -PropertyName 'preSharedKey', 'password'

    Replaces any old or new value of a preSharedKey or password property in $change.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        # The change, as ConvertFrom-MtEntraAuditEvent or ConvertFrom-MtIntuneAuditEvent returns it.
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Change,

        # The property names the catalogue redacts for the change's type.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]] $PropertyName
    )

    if (-not $PropertyName -or $PropertyName.Count -eq 0) { return }
    $names = [System.Collections.Generic.HashSet[string]]::new([string[]]$PropertyName, [System.StringComparer]::OrdinalIgnoreCase)
    foreach ($side in 'before', 'after') {
        if ($Change.Contains($side) -and $Change[$side]) {
            $Change[$side] = Protect-MtBackupJson -Json ([string]$Change[$side]) -PropertyName $PropertyName
        }
    }
    if (-not $Change.Contains('properties')) { return }
    $segment = [regex]'\.([A-Za-z_@][A-Za-z0-9_@-]*)|\[''((?:[^''\\]|\\.)*)''\]'
    foreach ($property in @($Change.properties)) {
        if (-not $property) { continue }
        $parts = @($segment.Matches([string]$property.path) | ForEach-Object { if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value } })
        $parts += [string]$property.name
        if (-not ($parts | Where-Object { $names.Contains($_) })) { continue }
        if ($null -ne $property.old) { $property.old = '[redacted]' }
        if ($null -ne $property.new) { $property.new = '[redacted]' }
    }
}
