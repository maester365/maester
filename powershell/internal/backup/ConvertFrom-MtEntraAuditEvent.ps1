function ConvertFrom-MtEntraAuditEvent {
    <#
    .SYNOPSIS
    Internal: One Entra audit event (directoryAudit) as a backup audit change, or $null when it is not about a type
    Backup-MtAuditHistory keeps.

    .DESCRIPTION
    Matches the event to a rule of its service (audit-history.json, sources.entra.services) by the words of its
    activity, or to a key object by the id of one of its targets, and returns the change: the catalogue type and key
    of the object, who made it, and what the event records of it.

    - full: the event holds the whole object before and after in one modified property (body), such as
      ConditionalAccessPolicy. before and after are those objects, as compact JSON text ($null for none: before of
      an add, after of a delete), which Write-MtBackupAuditChange writes as JSON.
    - properties: each modified property with its old and new value, and its path in the object.
    - whoOnly: who and when; the event names no values.

    .EXAMPLE
    ConvertFrom-MtEntraAuditEvent -AuditEvent $event -Source (Get-MtBackupAuditSource).sources.entra

    Returns the change an event of the Conditional Access service records, or $null.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        # The directoryAudit, as Graph returns it.
        [Parameter(Mandatory)]
        [object] $AuditEvent,

        # sources.entra of audit-history.json.
        [Parameter(Mandatory)]
        [object] $Source,

        # The ids of the key objects (users, groups, apps) whose changes are kept too.
        [Parameter()]
        [string[]] $KeyObject = @(),

        # The catalogue types to keep; all the rules' types when empty.
        [Parameter()]
        [string[]] $Type = @()
    )

    # Plumbing properties every event may carry, which say nothing about the object.
    $ignored = @('Included Updated Properties', 'ActorId.ServicePrincipalNames', 'TargetId.ServicePrincipalNames', 'SPN', 'DeletionType')

    $targets = @($AuditEvent.targetResources | Where-Object { $_ })
    $activity = [string]$AuditEvent.activityDisplayName
    $typeName = $null; $kind = $null; $body = $null; $target = $null

    # A key object read names the object it follows: that target wins over a policy the same event names, so the event
    # stays in the key object's history.
    if ($KeyObject.Count -gt 0) {
        $target = @($targets | Where-Object { $KeyObject -contains [string]$_.id })[0]
        if ($target) {
            $typeName = [string]$Source.keyObjectTypes.([string]$target.type)
            $kind = 'properties'
        }
    }
    if (-not $typeName) {
        $target = $null
        $service = @($Source.services | Where-Object { [string]$_.loggedByService -eq [string]$AuditEvent.loggedByService })[0]
        if ($service) {
            $rule = @($service.rules | Where-Object { $activity.IndexOf([string]$_.activity, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })[0]
            if ($rule) {
                $typeName = [string]$rule.type; $kind = [string]$rule.kind; $body = [string]$rule.body
                $target = @($targets | Where-Object { [string]$_.type -eq 'Policy' })[0]
                if (-not $target) { $target = $targets[0] }
            }
        }
    }
    if (-not $typeName -or -not $target) { return $null }
    if ($Type.Count -gt 0 -and $Type -notcontains $typeName -and -not ($KeyObject -contains [string]$target.id)) { return $null }

    $user = $AuditEvent.initiatedBy.user
    $app = $AuditEvent.initiatedBy.app
    $actor = [ordered]@{}
    if ($user -and ($user.userPrincipalName -or $user.id)) {
        $actor.upn = [string]$user.userPrincipalName
        $actor.id = [string]$user.id
        if ($user.ipAddress) { $actor.ipAddress = [string]$user.ipAddress }
    } elseif ($app) {
        $actor.app = [string]$app.displayName
        $actor.id = [string]$(if ($app.servicePrincipalId) { $app.servicePrincipalId } else { $app.appId })
    }

    $change = [ordered]@{
        id        = 'entra:' + [string]$AuditEvent.id
        source    = 'entra'
        eventId   = [string]$AuditEvent.id
        at        = ([datetime]$AuditEvent.activityDateTime).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [cultureinfo]::InvariantCulture)
        type      = $typeName
        key       = [string]$target.id
        name      = [string]$target.displayName
        activity  = $activity
        operation = ([string]$AuditEvent.operationType).ToLowerInvariant()
        result    = [string]$AuditEvent.result
        actor     = $actor
        kind      = $kind
    }

    $modified = @($target.modifiedProperties | Where-Object { $_ -and $ignored -notcontains [string]$_.displayName })
    if ($kind -eq 'full') {
        $whole = @($modified | Where-Object { [string]$_.displayName -eq $body })[0]
        if ($whole) {
            # Kept as the JSON text the event holds, so no value (a date) is read and written back another way.
            $change.before = ConvertTo-MtBackupAuditJson -Value ([string]$whole.oldValue)
            $change.after = ConvertTo-MtBackupAuditJson -Value ([string]$whole.newValue)
            return $change
        }
        # The event did not carry the object (another service's copy of the change): keep what it names.
        $change.kind = 'properties'
    }
    $properties = foreach ($property in $modified) {
        [ordered]@{
            name = [string]$property.displayName
            path = ConvertTo-MtBackupAuditPath -Name ([string]$property.displayName)
            old  = ConvertFrom-MtBackupAuditValue -Value ([string]$property.oldValue)
            new  = ConvertFrom-MtBackupAuditValue -Value ([string]$property.newValue)
        }
    }
    $change.properties = [object[]]@($properties)
    if ($change.properties.Count -eq 0) { $change.kind = 'whoOnly' }
    return $change
}
