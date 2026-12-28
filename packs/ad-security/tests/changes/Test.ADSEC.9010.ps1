function Test-MtAdsecDisplaySpecifierProgram {
    <#
    .SYNOPSIS
    Lists display specifier context menu entries that start a program rather than a registered extension.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9010',
        Title        = 'Directory console context menus should not run programs',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'privileged-access',
        ResourceType = 'Tenant',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1546'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:configuration:ReadProperty'),
        Tag          = ('ADSEC', 'ChangeDetection')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN "CN=DisplaySpecifiers,$($context.ConfigurationNamingContext)" -Filter '(|(adminContextMenu=*)(shellContextMenu=*))' -Attributes 'cn', 'adminContextMenu', 'shellContextMenu')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'The display specifiers could not be read.')
    }
    $rows = foreach ($entry in $entries) {
        $locale = Get-AdsecDnLabel -DistinguishedName ($entry.DistinguishedName -replace '^CN=[^,]+,', '')
        foreach ($attribute in 'adminContextMenu', 'shellContextMenu') {
            foreach ($value in @($entry.$attribute | Where-Object { $_ })) {
                if ([string]$value -match '^\s*\d+\s*,\s*\{[0-9a-fA-F-]{36}\}\s*$') { continue }
                # Windows ships a "Manage" entry that opens the Remote Storage console, in every language.
                if ([string]$entry.cn -eq 'remoteStorageServicePoint-Display' -and [string]$value -match '^\s*\d+\s*,[^,]*,\s*RsAdmin\.msc\s*$') { continue }
                [pscustomobject]@{ _Ids = @($entry.DistinguishedName, [string]$entry.cn); 'Display specifier' = "$($entry.cn) ($locale)"; Attribute = $attribute; Entry = [string]$value }
            }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9010' -Rows $rows `
        -PassSummary "Well done. None of the $($entries.Count) display specifier(s) with context menus starts a program." `
        -FailSummary '{0} context menu entry(ies) in the directory start a program when chosen in the administrative consoles.')
}
