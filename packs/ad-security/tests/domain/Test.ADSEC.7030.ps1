function Test-MtAdsecRiskySchemaClass {
    <#
    .SYNOPSIS
    Lists Java schema classes, and classes whose default security descriptor gives broad groups control of every object created from them.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7030',
        Title        = 'The schema should not contain the Java classes or classes that give everyone control of new objects',
        Product      = 'ad',
        Feature      = 'schema',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1222.001'),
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

    try {
        $classes = @(Invoke-AdsecLdapSearch -BaseDN $context.SchemaNamingContext -Scope OneLevel -Filter '(objectClass=classSchema)' -Attributes 'lDAPDisplayName', 'defaultSecurityDescriptor')
    } catch {
        return (Complete-AdsecInvestigate -Reason "The schema could not be read: $($_.Exception.Message)")
    }
    if ($classes.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No schema classes could be read.') }
    $java = 'javaContainer', 'javaObject', 'javaNamingReference', 'javaSerializedObject', 'javaMarshalledObject'
    $aliases = @{ WD = 'Everyone'; AU = 'Authenticated Users'; AN = 'Anonymous Logon'; DU = 'Domain Users'; DC = 'Domain Computers'; BU = 'Users' }
    # Windows' own classes whose default grant is by design: DNS zones let any user register names through
    # secure dynamic update, WMI filter parameters are created by Group Policy users, and computers store TPM
    # recovery information under the TPM container.
    $au = '^(AU|S-1-5-11)$'
    $builtIn = @{
        'dnsZone' = $au; 'dnsZoneScope' = $au; 'dnsZoneScopeContainer' = $au
        'msWMI-IntSetParam' = $au; 'msWMI-MergeablePolicyTemplate' = $au; 'msWMI-RangeParam' = $au
        'msWMI-SimplePolicyTemplate' = $au; 'msWMI-StringSetParam' = $au; 'msWMI-UintSetParam' = $au
        'msTPM-InformationObjectsContainer' = '^(DC|S-1-5-21-.+-515)$'
    }
    $codes = @{ GA = 'full control'; GW = 'write'; WD = 'change permissions'; WO = 'take ownership'; WP = 'write all properties'; CC = 'create all child objects' }
    $rows = foreach ($class in $classes) {
        $name = [string]$class.lDAPDisplayName
        if ($name -in $java) {
            [pscustomobject]@{ _Ids = @($class.DistinguishedName, $name); Class = $name; Problem = 'Java schema class (RFC 2713): Java applications that read objects of this class from the directory can be made to load and run code.' }
            continue
        }
        foreach ($match in [regex]::Matches([string]$class.defaultSecurityDescriptor, '\((A|OA);[^;]*;([^;]*);([^;]*);[^;]*;([^)]*)\)')) {
            $rights = $match.Groups[2].Value
            $objectType = $match.Groups[3].Value
            $trustee = $match.Groups[4].Value
            $label = if ($aliases.ContainsKey($trustee)) { $aliases[$trustee] }
            elseif ($trustee -match '^(S-1-1-0|S-1-5-11|S-1-5-7|S-1-5-32-545|S-1-5-21-.+-(513|515))$') { Resolve-AdsecSid -Sid $trustee }
            if (-not $label) { continue }
            $granted = @(
                if ($rights -match '^0x([0-9A-Fa-f]+)$') {
                    $mask = [Convert]::ToInt64($Matches[1], 16)
                    if ($mask -band 0x10000000) { $codes.GA }; if ($mask -band 0x40000000) { $codes.GW }; if ($mask -band 0x40000) { $codes.WD }; if ($mask -band 0x80000) { $codes.WO }
                    if (-not $objectType) { if ($mask -band 0x20) { $codes.WP }; if ($mask -band 0x1) { $codes.CC } }
                } else {
                    foreach ($code in [regex]::Matches($rights, '..') | ForEach-Object Value) {
                        if ($code -in 'GA', 'GW', 'WD', 'WO') { $codes[$code] }
                        elseif ($code -in 'WP', 'CC' -and -not $objectType) { $codes[$code] }
                    }
                }
            ) | Select-Object -Unique
            if ($builtIn.ContainsKey($name) -and $trustee -match $builtIn[$name]) { $granted = @($granted | Where-Object { $_ -ne $codes.CC }) }
            if ($granted.Count -gt 0) {
                [pscustomobject]@{ _Ids = @($class.DistinguishedName, $name); Class = $name; Problem = "Every new object of this class gives $label $($granted -join ', ') by default." }
            }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7030' -Rows $rows `
        -PassSummary 'Well done. The schema has no Java classes and no class that gives broad groups control of new objects.' `
        -FailSummary '{0} risky schema class finding(s).')
}
