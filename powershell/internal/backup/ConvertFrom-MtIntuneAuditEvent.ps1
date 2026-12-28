function ConvertFrom-MtIntuneAuditEvent {
    <#
    .SYNOPSIS
    Internal: One Intune audit event (auditEvent) as a backup audit change, or $null when it is not about a type
    Backup-MtAuditHistory keeps.

    .DESCRIPTION
    Intune names the object an event is about in its activity type, as the last word ("Patch DeviceCompliancePolicy",
    "Create DeviceCompliancePolicyAssignment", "updateSecurityGroups ManagedAppPolicy"), and in the resource type of
    each resource (Windows10CompliancePolicy, IosManagedAppProtection). The activity's word (without Assignment) is
    looked up first in sources.intune.resources of audit-history.json, then each resource's type.

    The object's key is the id of the first resource that is not an assignment; an assignment's own id is
    <policy id>_<group id>, so with only an assignment the key is the part before the _. The changed properties of
    every resource are kept with their old and new values; those of an assignment are under the path $.assignments.
    Reads and searches (activityOperationType Get or Search) are not changes and return $null.

    .EXAMPLE
    ConvertFrom-MtIntuneAuditEvent -AuditEvent $event -Source (Get-MtBackupAuditSource).sources.intune

    Returns the change of a compliance policy that the event records, or $null.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        # The auditEvent, as Graph returns it.
        [Parameter(Mandatory)]
        [object] $AuditEvent,

        # sources.intune of audit-history.json.
        [Parameter(Mandatory)]
        [object] $Source,

        # The catalogue types to keep; all the mapped types when empty.
        [Parameter()]
        [string[]] $Type = @()
    )

    if (@($Source.skipOperations) -contains [string]$AuditEvent.activityOperationType) { return $null }
    $resources = @($AuditEvent.resources | Where-Object { $_ })
    $word = @(([string]$AuditEvent.activityType).Split(' ', [System.StringSplitOptions]::RemoveEmptyEntries))[-1]
    if ($word -and $word.EndsWith('Assignment', [System.StringComparison]::Ordinal)) { $word = $word.Substring(0, $word.Length - 'Assignment'.Length) }
    $map = if ($word) { $Source.resources.$word } else { $null }
    if (-not $map) {
        foreach ($resource in $resources) {
            $map = $Source.resources.([string]$resource.auditResourceType)
            if ($map) { break }
        }
    }
    if (-not $map) { return $null }
    $typeName = [string]$map.type
    if ($Type.Count -gt 0 -and $Type -notcontains $typeName) { return $null }

    $isAssignment = { param($r) ([string]$r.auditResourceType).EndsWith('Assignment', [System.StringComparison]::Ordinal) }
    $main = @($resources | Where-Object { -not (& $isAssignment $_) })[0]
    $key = if ($main) { [string]$main.resourceId } elseif ($resources.Count -gt 0) { ([string]$resources[0].resourceId).Split('_')[0] } else { '' }
    if ([string]::IsNullOrEmpty($key)) { return $null }

    $actor = [ordered]@{}
    $who = $AuditEvent.actor
    if ($who.userPrincipalName) {
        $actor.upn = [string]$who.userPrincipalName
        $actor.id = [string]$who.userId
    } else {
        $actor.app = [string]$(if ($who.applicationDisplayName) { $who.applicationDisplayName } else { $who.servicePrincipalName })
        $actor.id = [string]$who.applicationId
    }
    if ($who.ipAddress) { $actor.ipAddress = [string]$who.ipAddress }

    $properties = foreach ($resource in $resources) {
        $assignment = & $isAssignment $resource
        foreach ($property in @($resource.modifiedProperties | Where-Object { $_ -and [string]$_.displayName -ne 'DeviceManagementAPIVersion' })) {
            $name = [string]$property.displayName
            [ordered]@{
                name = $(if ($assignment) { 'Assignment.' + $name } else { $name })
                path = $(if ($assignment) { '$.assignments' } else { ConvertTo-MtBackupAuditPath -Name $name })
                old  = ConvertFrom-MtBackupAuditValue -Value ([string]$property.oldValue)
                new  = ConvertFrom-MtBackupAuditValue -Value ([string]$property.newValue)
            }
        }
    }

    $change = [ordered]@{
        id         = 'intune:' + [string]$AuditEvent.id
        source     = 'intune'
        eventId    = [string]$AuditEvent.id
        at         = ([datetime]$AuditEvent.activityDateTime).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [cultureinfo]::InvariantCulture)
        type       = $typeName
        key        = $key
        name       = [string]$(if ($main) { $main.displayName } else { '' })
        activity   = [string]$AuditEvent.activity
        operation  = ([string]$AuditEvent.activityOperationType).ToLowerInvariant()
        result     = [string]$AuditEvent.activityResult
        actor      = $actor
        kind       = [string]$map.kind
        properties = [object[]]@($properties)
    }
    if ($change.kind -eq 'properties' -and $change.properties.Count -eq 0) { $change.kind = 'whoOnly' }
    if (-not $change.activity) { $change.activity = [string]$AuditEvent.activityType }
    return $change
}
