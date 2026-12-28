function Test-MtAdsecGpoTaskPreference {
    <#
    .SYNOPSIS
    Lists the scheduled tasks that Group Policy Preferences create on computers or for users.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6006',
        Title        = 'Scheduled tasks set by Group Policy should be reviewed',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'infrastructure',
        ResourceType = 'GroupPolicy',
        Severity     = 'Info',
        Mitre        = ('T1053.005', 'T1484.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:groupPolicyContainer:ReadProperty', 'ActiveDirectory:File:SYSVOL:Read'),
        Tag          = ('ADSEC', 'GroupPolicy', 'SYSVOL')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads SYSVOL over SMB, which needs Windows.'
        return $null
    }
    $policies = @(Get-AdsecSysvolPolicy)
    if ($policies.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No Group Policy objects could be read from the domain, so this could not be checked.') }
    $critical = Get-AdsecCriticalGpoLink
    $unreadable = [System.Collections.Generic.List[object]]::new()
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        try {
            $items = @(Get-AdsecGpoPreferenceItem -Policy $policy -File 'ScheduledTasks\ScheduledTasks.xml' -Element 'Task', 'ImmediateTask', 'TaskV2', 'ImmediateTaskV2')
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "ScheduledTasks.xml: $($_.Exception.Message)"
            continue
        }
        foreach ($item in $items) {
            $properties = $item.Properties
            if ($null -eq $properties) { continue }
            $programs = foreach ($exec in $properties.SelectNodes(".//*[local-name()='Exec']")) {
                $commandNode = $exec.SelectSingleNode("*[local-name()='Command']")
                $argumentNode = $exec.SelectSingleNode("*[local-name()='Arguments']")
                (@($(if ($commandNode) { $commandNode.InnerText }), $(if ($argumentNode) { $argumentNode.InnerText })) | Where-Object { $_ }) -join ' '
            }
            $command = if (@($programs).Count -gt 0) { @($programs) -join '; ' }
            elseif ($properties.GetAttribute('appName')) { (@($properties.GetAttribute('appName'), $properties.GetAttribute('args')) | Where-Object { $_ }) -join ' ' }
            else { '(no program)' }
            $userId = $properties.SelectSingleNode(".//*[local-name()='Principal']/*[local-name()='UserId']")
            $runAs = if ($properties.GetAttribute('runAs')) { $properties.GetAttribute('runAs') } elseif ($userId) { $userId.InnerText } else { 'Not set' }
            $name = $item.Element.GetAttribute('name')
            [pscustomobject]@{
                _Ids         = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName, $name)
                GPO          = $policy.DisplayName
                'Linked to'  = $critical[$policy.Guid.ToLowerInvariant()]
                'Applies to' = $item.Scope
                Task         = $name
                Kind         = if ($item.Element.LocalName -like 'Immediate*') { 'Immediate (runs once)' } else { 'Scheduled' }
                'Runs as'    = $runAs
                Command      = $command
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6006' -Rows $rows -Unreadable $unreadable `
        -NothingFound 'No GPO that was read sets a scheduled task' `
        -PassSummary 'Well done. No Group Policy object sets a scheduled task.' `
        -FailSummary '{0} scheduled task(s) are set by Group Policy. Confirm that each one is expected, and exclude it once reviewed.')
}
