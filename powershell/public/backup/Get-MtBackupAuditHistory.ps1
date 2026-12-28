function Get-MtBackupAuditHistory {
    <#
    .SYNOPSIS
    Gets the configuration changes Backup-MtAuditHistory saved from a tenant's audit logs, with who made each one.

    .DESCRIPTION
    Reads audit/<tenant id>/ of a backup store and returns the changes, oldest first. Each change has:

    - id (source:eventId), source (entra or intune), at (UTC), type (the catalogue type), key (the object's key in the
      store, '' for a tenant setting), objectId (the id the audit log names) and name of the object
    - activity, operation (add, update, delete, patch, create, ...), result
    - actor: upn and id of the person, or app and id of the app, that made the change
    - kind: full (before and after hold the whole object), properties (properties lists each changed property with its
      name, its path in the object such as $.passwordMinimumLength, and old and new), or whoOnly (no values)

    -ListTypes lists the catalogue types the audit sources map instead.

    .EXAMPLE
    Get-MtBackupAuditHistory -Path ./maester-backup -Type entra/conditional-access-policy |
        Format-Table at, name, activity, @{ n = 'by'; e = { $_.actor.upn ?? $_.actor.app } }

    Lists who changed which Conditional Access policy, and when.

    .EXAMPLE
    Get-MtBackupAuditHistory -Type entra/conditional-access-policy -Key 'fa4efa4e-0000-4000-8000-0000000000ca' -From (Get-Date).AddDays(-7)

    Returns the changes of one policy in the last seven days.

    .LINK
    https://maester.dev/docs/commands/Get-MtBackupAuditHistory
    #>
    [CmdletBinding(DefaultParameterSetName = 'Changes')]
    [OutputType([pscustomobject], [string])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter(Position = 0, ParameterSetName = 'Changes')]
        [string] $Path = './maester-backup',

        # The tenant. Defaults to the only tenant the store has audit history of.
        [Parameter(ParameterSetName = 'Changes')]
        [string] $TenantId,

        # Only the changes of these catalogue types.
        [Parameter(ParameterSetName = 'Changes')]
        [string[]] $Type,

        # Only the changes of the object with this key (its id).
        [Parameter(ParameterSetName = 'Changes')]
        [string] $Key,

        # Only the changes made at or after this time.
        [Parameter(ParameterSetName = 'Changes')]
        [datetime] $From,

        # Only the changes made before this time.
        [Parameter(ParameterSetName = 'Changes')]
        [datetime] $To,

        # List the catalogue types the audit sources map.
        [Parameter(Mandatory, ParameterSetName = 'Types')]
        [switch] $ListTypes,

        # Another audit-history.json; used by Maester's tests.
        [Parameter(DontShow)]
        [string] $SourcePath
    )

    Write-Verbose 'Reading audit history from the backup store.'
    if ($ListTypes) {
        $sourceParameters = @{}
        if ($SourcePath) { $sourceParameters.Path = $SourcePath }
        $sources = (Get-MtBackupAuditSource @sourceParameters).sources
        $names = @($sources.entra.services | ForEach-Object { $_.rules } | ForEach-Object { [string]$_.type })
        $names += @($sources.intune.resources.PSObject.Properties | ForEach-Object { [string]$_.Value.type })
        # The types of key objects (users, groups, apps), whose changes are kept only for the objects -KeyObject names.
        $names += @($sources.entra.keyObjectTypes.PSObject.Properties | ForEach-Object { [string]$_.Value })
        return $names | Sort-Object -Unique
    }

    $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $auditRoot = [System.IO.Path]::Combine($root, 'audit')
    if (-not $TenantId) {
        $tenants = @(if ([System.IO.Directory]::Exists($auditRoot)) { [System.IO.Directory]::GetDirectories($auditRoot) | ForEach-Object { [System.IO.Path]::GetFileName($_) } })
        if ($tenants.Count -eq 0) { return }
        if ($tenants.Count -gt 1) { throw "The store has the audit history of $($tenants.Count) tenants. Name one with -TenantId." }
        $TenantId = $tenants[0]
    }
    $folder = Get-MtBackupAuditFolder -Root $root -TenantId $TenantId
    if (-not [System.IO.Directory]::Exists($folder)) { return }

    $fromText = if ($PSBoundParameters.ContainsKey('From')) { $From.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [cultureinfo]::InvariantCulture) } else { $null }
    $toText = if ($PSBoundParameters.ContainsKey('To')) { $To.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [cultureinfo]::InvariantCulture) } else { $null }
    $fromUtc = if ($fromText) { $From.ToUniversalTime() } else { $null }
    $toUtc = if ($toText) { $To.ToUniversalTime() } else { $null }
    $months = @([System.IO.Directory]::GetFiles($folder, '*.jsonl') | Where-Object { [System.IO.Path]::GetFileNameWithoutExtension($_) -match '^\d{4}-\d{2}$' } | Sort-Object)
    $changes = foreach ($file in $months) {
        $month = [System.IO.Path]::GetFileNameWithoutExtension($file)
        if ($fromText -and [string]::CompareOrdinal($month, $fromText.Substring(0, 7)) -lt 0) { continue }
        if ($toText -and [string]::CompareOrdinal($month, $toText.Substring(0, 7)) -gt 0) { continue }
        foreach ($change in @(Read-MtBackupAuditFile -Path $file)) {
            # at is kept as text: ConvertFrom-Json would read it as a local time.
            $at = [string]$change.at
            if ($change.at -is [datetime]) { $at = $change.at.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [cultureinfo]::InvariantCulture); $change.at = $at }
            if ($Type -and $Type -notcontains [string]$change.type) { continue }
            if ($PSBoundParameters.ContainsKey('Key') -and [string]$change.key -ne $Key) { continue }
            if ($fromText -or $toText) {
                # Compared as UTC times, so a bound finer than a millisecond keeps its precision.
                $atTime = [datetime]::Parse($at, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal)
                if ($fromText -and $atTime -lt $fromUtc) { continue }
                if ($toText -and $atTime -ge $toUtc) { continue }
            }
            $change
        }
    }
    $changes | Sort-Object -Property { [string]$_.at }, { [string]$_.id }
}
