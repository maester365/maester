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
        Mitre = 'None',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:Schema/*:ReadProperty',
        Author = 'soulemike'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $state = Get-MtADDomainState -Categories Schema
    if ($null -eq $state.SchemaObjects -or $null -eq $state.SchemaContainer) {
        throw 'Active Directory schema object inventory or container is unavailable; Windows LAPS schema presence cannot be assessed.'
    }

    # Match LDAP display names, not schema CNs (for example, ms-LAPS-Password).
    $names = @($state.SchemaObjects | Where-Object { $_.ObjectClass -contains 'attributeSchema' } | ForEach-Object { $_.LdapDisplayName })
    $windowsPassword = $names -contains 'msLAPS-Password'
    $windowsExpiration = $names -contains 'msLAPS-PasswordExpirationTime'
    $legacyPassword = $names -contains 'ms-Mcs-AdmPwd'
    $legacyExpiration = $names -contains 'ms-Mcs-AdmPwdExpirationTime'
    $windowsPair = $windowsPassword -and $windowsExpiration
    $legacyPair = $legacyPassword -and $legacyExpiration

    $summary = if ($windowsPair) {
        'Well done. The base Windows LAPS schema pair is present.'
    } else {
        'The base Windows LAPS schema pair was not found. If using Active Directory backup, verify schema read access and review the Windows LAPS schema extension. Legacy Microsoft LAPS does not satisfy this check.'
    }
    $result = "$summary This check does not validate LAPS policy, permissions, encryption, or password rotation, and does not read password values.`n`n"
    $result += "| Schema evidence | Present |`n| --- | --- |`n| msLAPS-Password | $windowsPassword |`n| msLAPS-PasswordExpirationTime | $windowsExpiration |`n"
    $result += "| ms-Mcs-AdmPwd | $legacyPassword |`n| ms-Mcs-AdmPwdExpirationTime | $legacyExpiration |`n"
    $result += "| Windows LAPS base schema pair present | $windowsPair |`n| Legacy Microsoft LAPS schema pair present | $legacyPair |`n"

    Add-MtTestResultDetail -Result $result
    return $windowsPair
}
