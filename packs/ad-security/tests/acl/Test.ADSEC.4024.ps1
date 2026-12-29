function Test-MtAdsecGmsaKeyControl {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can read or change KDS root keys, from which every gMSA password is derived, or change which accounts may read a gMSA's password.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4024',
        Title        = 'Only Tier 0 principals should control KDS root keys or who may read gMSA passwords',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1555', 'T1098'),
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
    $kds = "CN=Master Root Keys,CN=Group Key Distribution Service,CN=Services,$($context.ConfigurationNamingContext)"
    $bits = Get-AdsecAccessMaskBit
    $rootKeyData = Get-AdsecWellKnownGuid -Name 'msKds-RootKeyData'
    $skip = [System.Collections.Generic.HashSet[string]]::new([string[]]@('S-1-5-10', 'S-1-3-0', 'S-1-3-4', 'S-1-5-9', 'S-1-5-18'), [System.StringComparer]::OrdinalIgnoreCase)
    $read = 0
    $rows = [System.Collections.Generic.List[object]]::new()
    $keyObjects = @(
        try { Invoke-AdsecLdapSearch -BaseDN $kds -Scope Base -Filter '(objectClass=*)' -Attributes 'cn', 'objectClass', 'nTSecurityDescriptor' -SecurityDescriptor } catch { $null }
        try { Invoke-AdsecLdapSearch -BaseDN $kds -Scope OneLevel -Filter '(objectClass=msKds-ProvRootKey)' -Attributes 'cn', 'objectClass', 'nTSecurityDescriptor' -SecurityDescriptor } catch { $null }
    ) | Where-Object { $_ }
    foreach ($object in $keyObjects) {
        if ($null -eq $object.nTSecurityDescriptor) { continue }
        $read++
        $isKey = @($object.objectClass) -contains 'msKds-ProvRootKey'
        $label = if ($isKey) { "KDS root key $($object.cn)" } else { 'Master Root Keys container' }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$object.nTSecurityDescriptor)
        $parameters = @{ Property = @(); ExtendedRight = @() }
        if (-not $isKey) { $parameters.ChildClass = @('msKds-ProvRootKey') }
        $found = @{}
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner -RightParameters $parameters) {
            $found[$grant.Sid] = [System.Collections.Generic.SortedSet[string]]::new([string[]]@($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' }))
        }
        # Reading a root key's msKds-RootKeyData is enough to compute every gMSA password derived from it.
        if ($isKey) {
            foreach ($ace in $descriptor.Aces) {
                if (-not (Test-AdsecAceAppliesToObject -Ace $ace)) { continue }
                $sid = $ace.Sid.ToString()
                if ($skip.Contains($sid) -or (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged -AsTrustee)) { continue }
                $mask = [long]$ace.AccessMask
                $readsKey = ($mask -band 0x80000000) -or ($mask -band $bits.GenericAll) -or (($mask -band $bits.ReadProperty) -and ($ace.ObjectType -eq [guid]::Empty -or ($rootKeyData -and $ace.ObjectType -eq $rootKeyData)))
                if (-not $readsKey) { continue }
                if (-not $found.ContainsKey($sid)) { $found[$sid] = [System.Collections.Generic.SortedSet[string]]::new() }
                [void]$found[$sid].Add('ReadProperty (msKds-RootKeyData)')
            }
        }
        foreach ($sid in $found.Keys) {
            if ($found[$sid].Count -eq 0) { continue }
            $rows.Add([pscustomobject]@{ _Ids = @($sid, (Resolve-AdsecSid -Sid $sid), [string]$object.DistinguishedName); Object = $label; Principal = Get-AdsecPrincipalLabel -Sid $sid; Rights = @($found[$sid]) -join ', ' })
        }
    }
    try {
        $accounts = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(objectClass=msDS-GroupManagedServiceAccount)' -Attributes 'sAMAccountName', 'nTSecurityDescriptor' -SecurityDescriptor)
    } catch {
        return (Complete-AdsecInvestigate -Reason "The group managed service accounts could not be read: $($_.Exception.Message)")
    }
    $unreadAccounts = 0
    foreach ($account in $accounts) {
        if ($null -eq $account.nTSecurityDescriptor) { $unreadAccounts++; continue }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$account.nTSecurityDescriptor)
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner -RightParameters @{ Property = @('msDS-GroupMSAMembership'); ExtendedRight = @() }) {
            $granted = @($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' })
            if ($granted.Count -eq 0) { continue }
            $rows.Add([pscustomobject]@{ _Ids = @($grant.Sid, (Resolve-AdsecSid -Sid $grant.Sid), [string]$account.DistinguishedName, [string]$account.sAMAccountName); Object = "gMSA $($account.sAMAccountName)"; Principal = Get-AdsecPrincipalLabel -Sid $grant.Sid; Rights = $granted -join ', ' })
        }
    }
    if ($read -eq 0 -and $accounts.Count -gt 0) { return (Complete-AdsecInvestigate -Reason "The domain has $($accounts.Count) gMSA(s), but the permissions of the KDS root keys ($kds) could not be read.") }
    $notes = @(
        if ($read -eq 0) { 'The forest has no KDS root key container that could be read, so only gMSAs were checked.' }
        if ($unreadAccounts -gt 0) { "The permissions of $unreadAccounts gMSA(s) could not be read." }
    )
    return (Complete-AdsecCheck -TestId 'ADSEC.4024' -Rows $rows -Note ($notes -join ' ') `
        -PassSummary "Well done. Only Tier 0 principals can read or change the KDS root keys or change who may read the passwords of the $($accounts.Count) gMSA(s)." `
        -FailSummary '{0} permission(s) let principals outside Tier 0 read or change KDS root keys, or change who may read a gMSA''s password.')
}
