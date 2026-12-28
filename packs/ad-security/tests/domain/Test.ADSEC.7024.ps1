function Test-MtAdsecLdapAuthorizationHeuristics {
    <#
    .SYNOPSIS
    Checks that dSHeuristics does not turn off the CVE-2021-42291 protections (characters 28 and 29) or the encryption requirement for confidential attributes (character 31).
    #>
    [MaesterTest(
        Id           = 'ADSEC.7024',
        Title        = 'LDAP add and ownership protections and confidential attribute encryption should not be turned off',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1098'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Domain')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $value = Get-AdsecDsHeuristic
    if ($null -eq $value) { return (Complete-AdsecInvestigate -Reason 'The dSHeuristics value could not be read.') }
    $settings = @(
        [pscustomobject]@{ Position = 28; Name = 'AttributeAuthorizationOnLDAPAdd'; Meaning = 'the extra authorization checks on objects added over LDAP are turned off' }
        [pscustomobject]@{ Position = 29; Name = 'BlockOwnerImplicitRights'; Meaning = 'the limit on the implicit rights of an object''s owner is turned off' }
    )
    $rows = @(
        foreach ($setting in $settings) {
            if ((Get-AdsecDsHeuristicChar -Value $value -Position $setting.Position) -eq '2') {
                [pscustomobject]@{ Setting = $setting.Name; Character = $setting.Position; Meaning = "Character $($setting.Position) is 2: $($setting.Meaning) (CVE-2021-42291)." }
            }
        }
        $char = Get-AdsecDsHeuristicChar -Value $value -Position 31
        if ($char -and $char -ne '0') {
            $bits = 0
            $operations = if ([int]::TryParse($char, [ref]$bits)) { @(if ($bits -band 1) { 'search' }; if ($bits -band 2) { 'modify' }; if ($bits -band 4) { 'add' }) -join ', ' } else { 'unknown operations' }
            [pscustomobject]@{ Setting = 'DisableConfidentialAttributeEncryptionRequirements'; Character = 31; Meaning = "Character 31 is $($char): confidential attributes can be used over unencrypted connections ($operations)." }
        }
    )
    $notExplicit = @(28, 29 | Where-Object { (Get-AdsecDsHeuristicChar -Value $value -Position $_) -notin '1', '2' })
    $note = if ($notExplicit.Count -gt 0) { "Character(s) $($notExplicit -join ' and ') are not set to 1. Updated domain controllers enforce the protections anyway; ANSSI's highest level asks for 1 explicitly." }
    return (Complete-AdsecCheck -TestId 'ADSEC.7024' -Rows $rows -Note $note `
        -PassSummary 'Well done. The LDAP add and ownership protections and the confidential attribute encryption requirement are not turned off.' `
        -FailSummary '{0} dSHeuristics setting(s) turn off LDAP protections in the forest.')
}
