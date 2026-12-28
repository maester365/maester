function Test-MtAdsecDomainComputersWrite {
    <#
    .SYNOPSIS
    Lists permissions that let the Domain Computers group change the domain, its OUs and containers, AdminSDHolder, Group Policy objects or Tier 0 objects.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4022',
        Title        = 'Domain Computers should not have write permissions on directory objects',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1222.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    if (-not $context.DomainSid) { return (Complete-AdsecInvestigate -Reason 'The domain SID could not be read, so the Domain Computers group cannot be identified.') }
    $domainComputers = "$($context.DomainSid.Value)-515"
    $root = $context.DefaultNamingContext
    $map = Get-AdsecSchemaGuidMap
    $guidMap = if ($map) { $map.ByGuid } else { @{} }
    $applyGroupPolicy = [guid]'edacfd8f-ffb3-11d1-b41d-00a0c968f939'
    # Where delegations are set: the domain root, OUs and default containers, AdminSDHolder, the Policies
    # container and every GPO, and the Tier 0 objects.
    $targets = [System.Collections.Generic.List[object]]::new()
    foreach ($container in Get-AdsecOrganizationalContainer) { $targets.Add([pscustomobject]@{ Label = $container.DistinguishedName; Descriptor = $container.Descriptor }) }
    $searches = @(
        @{ BaseDN = "CN=AdminSDHolder,CN=System,$root"; Scope = 'Base'; Filter = '(objectClass=*)' }
        @{ BaseDN = "CN=Policies,CN=System,$root"; Scope = 'Base'; Filter = '(objectClass=*)' }
        @{ BaseDN = "CN=Policies,CN=System,$root"; Scope = 'OneLevel'; Filter = '(objectClass=groupPolicyContainer)' }
    )
    foreach ($search in $searches) {
        foreach ($entry in @(try { Invoke-AdsecLdapSearch @search -Attributes 'displayName', 'nTSecurityDescriptor' -SecurityDescriptor } catch { $null })) {
            if ($null -eq $entry) { continue }
            $label = if ($entry.displayName) { "GPO $($entry.displayName)" } else { [string]$entry.DistinguishedName }
            $targets.Add([pscustomobject]@{ Label = $label; Descriptor = if ($entry.nTSecurityDescriptor) { Get-AdsecSecurityDescriptor -Bytes ([byte[]]$entry.nTSecurityDescriptor) } })
        }
    }
    foreach ($object in Get-AdsecTier0Object -Privileged $privileged) {
        $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $object.DistinguishedName } catch { $null }
        $targets.Add([pscustomobject]@{ Label = "$($object.Name) (Tier 0 $($object.ObjectClass))"; Descriptor = $descriptor })
    }
    $unread = @($targets | Where-Object { $null -eq $_.Descriptor }).Count
    if ($unread -eq $targets.Count) { return (Complete-AdsecInvestigate -Reason 'The permissions of the domain, its OUs and the other objects this check reads could not be read.') }
    $rows = foreach ($target in $targets | Where-Object { $_.Descriptor }) {
        $rights = [System.Collections.Generic.SortedSet[string]]::new()
        $appliesTo = [System.Collections.Generic.SortedSet[string]]::new()
        if ($target.Descriptor.Owner -and $target.Descriptor.Owner.ToString() -eq $domainComputers) { [void]$rights.Add('Owner (can change permissions)'); [void]$appliesTo.Add('this object') }
        foreach ($ace in $target.Descriptor.Aces) {
            # Inherited entries are reported where they are set.
            if ($ace.IsInherited -or $ace.Sid.ToString() -ne $domainComputers) { continue }
            if ($ace.ObjectType -eq $applyGroupPolicy) { continue }
            $granted = @(Get-AdsecAceRight -Ace $ace -GuidMap $guidMap)
            if ($granted.Count -eq 0) { continue }
            foreach ($right in $granted) { [void]$rights.Add($right) }
            $class = if ($ace.InheritedObjectType -eq [guid]::Empty) { 'all objects' }
            elseif ($guidMap.ContainsKey($ace.InheritedObjectType.ToString())) { "$($guidMap[$ace.InheritedObjectType.ToString()].Name) objects" }
            else { "objects of class $($ace.InheritedObjectType)" }
            [void]$appliesTo.Add($class)
        }
        if ($rights.Count -eq 0) { continue }
        [pscustomobject]@{ _Ids = @($target.Label); Object = $target.Label; Rights = @($rights) -join ', '; 'Applies to' = @($appliesTo) -join ', ' }
    }
    $note = if ($unread -gt 0) { "The permissions of $unread object(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4022' -Rows $rows -Note $note `
        -PassSummary "Well done. Domain Computers has no write permission on the $($targets.Count - $unread) object(s) read." `
        -FailSummary '{0} object(s) give the Domain Computers group write permissions, which any computer account (including one a user creates) can use.')
}
