function Test-MtAdLapsInstalledStatus {
    <#
    .SYNOPSIS
    Checks for the base Windows LAPS schema pair and reports legacy Microsoft LAPS separately.

    .DESCRIPTION
    Checks the attributeSchema definitions for the Windows LAPS password and
    expiration fields used by Active Directory backup. Both definitions must be
    visible for the check to pass. The legacy pair is reported for migration
    context and does not satisfy the check. No computer password values are read,
    and schema presence does not establish client policy, encryption, or rotation.

    .EXAMPLE
    Invoke-Maester -TestId AD-SCH-05

    After connecting to Active Directory over LDAPS or StartTLS, shows separate base schema statuses for Windows LAPS and legacy Microsoft LAPS.

    .LINK
    https://maester.dev/docs/tests/AD-SCH-05
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'LAPS is a product acronym.')]
    [MaesterTest(
        Id = 'AD-SCH-05',
        Title = 'The base Windows LAPS schema pair should be present in Active Directory',
        Product = 'ad',
        Feature = 'schema',
        Area = 'privileged-access',
        ResourceType = 'Tenant',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1078.003',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:Schema/*:ReadProperty',
        Author = 'soulemike'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $state = Get-MtAdSchemaInventory
    if ($null -eq $state.SchemaContainer) {
        throw 'Active Directory schema container is unavailable; Windows LAPS schema presence cannot be assessed.'
    }

    # Match LDAP display names, not schema CNs (for example, ms-LAPS-Password).
    $names = @($state.SchemaObjects | Where-Object { $_.ObjectClass -contains 'attributeSchema' } | ForEach-Object { $_.LdapDisplayName })
    $windowsPassword = $names -contains 'msLAPS-Password'
    $windowsExpiration = $names -contains 'msLAPS-PasswordExpirationTime'
    $legacyPassword = $names -contains 'ms-Mcs-AdmPwd'
    $legacyExpiration = $names -contains 'ms-Mcs-AdmPwdExpirationTime'
    $windowsPair = $windowsPassword -and $windowsExpiration
    $legacyPair = $legacyPassword -and $legacyExpiration

    $windowsStatus = if ($windowsPair) { 'Base schema ready' } elseif ($windowsPassword -or $windowsExpiration) { 'Incomplete base schema' } else { 'Schema not detected' }
    $legacyStatus = if ($legacyPair) { 'Base schema ready' } elseif ($legacyPassword -or $legacyExpiration) { 'Incomplete base schema' } else { 'Schema not detected' }
    $summary = if ($windowsPair) {
        'Well done. The Windows LAPS base schema prerequisite for Active Directory backup is met.'
    } else {
        'The Windows LAPS base schema prerequisite for Active Directory backup is not met. If AD backup is intended, verify schema read access and review the Windows LAPS schema extension. The legacy schema cannot satisfy this prerequisite.'
    }
    $result = "$summary`n`n| LAPS variant | AD backup schema status |`n| --- | --- |`n"
    $result += "| Windows LAPS | $windowsStatus |`n| Legacy Microsoft LAPS | $legacyStatus |`n`n"
    $result += "Deployment and password rotation were not assessed for either variant. No password values were read.`n`n"
    $result += "| Schema evidence | Definition visible |`n| --- | --- |`n| msLAPS-Password | $windowsPassword |`n| msLAPS-PasswordExpirationTime | $windowsExpiration |`n"
    $result += "| ms-Mcs-AdmPwd | $legacyPassword |`n| ms-Mcs-AdmPwdExpirationTime | $legacyExpiration |`n"

    Add-MtTestResultDetail -Result $result
    return $windowsPair
}
