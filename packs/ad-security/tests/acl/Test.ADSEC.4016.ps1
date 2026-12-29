function Test-MtAdsecDpapiBackupKeyAccess {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 with read or control rights on the domain's DPAPI backup key objects.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4016',
        Title        = 'Only Tier 0 principals should have access to the DPAPI backup keys',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1555', 'T1222.001'),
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
    $keys = @(Invoke-AdsecLdapSearch -BaseDN "CN=System,$($context.DefaultNamingContext)" -Scope OneLevel -Filter '(&(objectClass=secret)(cn=BCKUPKEY_*))' -Attributes 'cn', 'nTSecurityDescriptor' -SecurityDescriptor)
    if ($keys.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'The DPAPI backup key objects (CN=BCKUPKEY_*,CN=System) could not be read. Every domain has them; run the check as a Domain Admin.') }
    $bits = Get-AdsecAccessMaskBit
    $skip = 'S-1-5-10', 'S-1-3-0', 'S-1-3-4', 'S-1-5-9', 'S-1-5-18'
    $rows = foreach ($key in $keys) {
        if (-not $key.nTSecurityDescriptor) { continue }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$key.nTSecurityDescriptor)
        $found = [ordered]@{}
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner -RightParameters @{ Property = @(); ExtendedRight = @() }) {
            $found[$grant.Sid] = [System.Collections.Generic.SortedSet[string]]::new([string[]]@($grant.Rights))
        }
        # Explicit read access: the key objects should be readable by Tier 0 alone.
        foreach ($ace in $descriptor.Aces) {
            if ($ace.IsInherited -or $ace.AceQualifier -ne 'AccessAllowed' -or $ace.InheritOnly) { continue }
            $sid = $ace.Sid.ToString()
            if ($sid -in $skip -or (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged -AsTrustee)) { continue }
            $read = (($ace.AccessMask -band $bits.ReadProperty) -and $ace.ObjectType -eq [guid]::Empty) -or ($ace.AccessMask -band 0x80000000)
            if (-not $read) { continue }
            if (-not $found.Contains($sid)) { $found[$sid] = [System.Collections.Generic.SortedSet[string]]::new() }
            [void]$found[$sid].Add('ReadProperty (all properties)')
        }
        foreach ($sid in $found.Keys) {
            New-AdsecPrincipalRow -Grant ([pscustomobject]@{ Sid = $sid; Rights = $found[$sid]; AppliesTo = @() }) -Id ([string]$key.DistinguishedName) -Before ([ordered]@{ 'Key object' = [string]$key.cn })
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4016' -Rows $rows `
        -PassSummary "Well done. Only Tier 0 principals have access to the $($keys.Count) DPAPI backup key object(s)." `
        -FailSummary '{0} permission(s) on the DPAPI backup key objects are held outside Tier 0.')
}
