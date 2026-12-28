function Test-MtAdsecCaClientDcChase {
    <#
    .SYNOPSIS
    Lists enterprise CAs with EDITF_ENABLECHASECLIENTDC on that do not have the July 2026 security update.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5017',
        Title        = 'CAs should not chase requester identities to a domain controller the client names (CVE-2026-54121)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1649', 'T1068'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:pKIEnrollmentService:ReadProperty', 'ActiveDirectory:Remote:Registry:Read'),
        Tag          = ('ADSEC', 'CertificateServices', 'Remote')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads the CA servers over CIM, which needs Windows.'
        return $null
    }
    $pki = Get-AdsecPkiState
    if ($null -eq $pki -or -not $pki.Readable) { return (Complete-AdsecInvestigate -Reason 'The AD CS objects in the configuration partition could not be read.') }
    if ($pki.Cas.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.5017' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest.' -FailSummary 'Not applicable.')
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    # First build with the July 14, 2026 fix, by Windows Server build (Microsoft Security Update Guide).
    $fixed = @{
        9200  = @{ Revision = 26226; Update = 'KB5099445'; Name = 'Windows Server 2012' }
        9600  = @{ Revision = 23291; Update = 'KB5099444'; Name = 'Windows Server 2012 R2' }
        14393 = @{ Revision = 9339; Update = 'KB5099535'; Name = 'Windows Server 2016' }
        17763 = @{ Revision = 9020; Update = 'KB5099538'; Name = 'Windows Server 2019' }
        20348 = @{ Revision = 5386; Update = 'KB5099540'; Name = 'Windows Server 2022' }
        26100 = @{ Revision = 33158; Update = 'KB5099536'; Name = 'Windows Server 2025' }
    }
    $patchedWithFlag = [System.Collections.Generic.List[string]]::new()
    $versionKey = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $rows = foreach ($ca in $pki.Cas) {
        $configuration = Get-AdsecCaConfiguration -Ca $ca
        if ($configuration.Status -ne 'Read') { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): $($configuration.Error)"); continue }
        if ($null -eq $configuration.EditFlags) { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): the policy module's EditFlags could not be read."); continue }
        if (([long]$configuration.EditFlags -band 0x100000) -eq 0) { continue }
        $buildValue = Get-AdsecRemoteRegistryValue -ComputerName $ca.DnsHostName -Key $versionKey -ValueName 'CurrentBuildNumber' -Type String
        $revisionValue = Get-AdsecRemoteRegistryValue -ComputerName $ca.DnsHostName -Key $versionKey -ValueName 'UBR' -Type DWord
        $build = 0
        if ($buildValue.Status -ne 'Read' -or -not [int]::TryParse([string]$buildValue.Value, [ref]$build) -or $revisionValue.Status -ne 'Read') {
            $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): the chase flag is on, but the server's Windows build could not be read.")
            continue
        }
        $revision = [long]$revisionValue.Value
        $installed = "$build.$revision"
        if ($fixed.ContainsKey($build)) {
            $target = $fixed[$build]
            if ($revision -ge $target.Revision) { $patchedWithFlag.Add("$($ca.Name) ($installed)"); continue }
            $needed = "$($target.Update) or later ($($target.Name), build $build.$($target.Revision))"
        } elseif ($build -lt 9200) {
            $needed = 'A supported Windows Server version: no update exists for this one'
        } else {
            $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): the chase flag is on, and Windows build $installed is not one this check knows the fixed build for.")
            continue
        }
        [pscustomobject]@{
            _Ids            = @($ca.Name, $ca.DistinguishedName, $ca.DnsHostName)
            CA              = $ca.Name
            Server          = $ca.DnsHostName
            'Windows build' = $installed
            Needs           = $needed
        }
    }
    $note = if ($patchedWithFlag.Count -gt 0) { "$($patchedWithFlag.Count) CA(s) have EDITF_ENABLECHASECLIENTDC on but the July 2026 update installed, which checks the domain controller before the CA contacts it: $($patchedWithFlag -join ', ')." }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.5017' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'CA(s)' -Note $note `
        -NothingFound 'No CA that could be read is exposed to CVE-2026-54121' `
        -PassSummary "Well done. None of the $($pki.Cas.Count) enterprise CA(s) is exposed to CVE-2026-54121: the chase flag is off or the July 2026 update is installed." `
        -FailSummary '{0} CA(s) can be made to put a domain controller''s identity in a certificate requested by any domain user (CVE-2026-54121).')
}
