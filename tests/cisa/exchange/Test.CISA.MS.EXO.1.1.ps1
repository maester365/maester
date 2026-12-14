function Test-MtCisaAutoExternalForwarding {
    <#
    .SYNOPSIS
    Checks automatic forwarding to external domains.

    .DESCRIPTION
    Automatic forwarding to external domains SHALL be disabled, except for specific approved remote domains.

    .EXAMPLE
    Test-MtCisaAutoExternalForwarding

    Returns true if no unapproved remote domain is enabled for automatic forwarding.

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaAutoExternalForwarding
    #>
    [MaesterTest(
        Id = 'CISA.MS.EXO.1.1',
        Title = 'Automatic forwarding to external domains SHALL be disabled.',
        Product = 'exchange',
        Feature = 'mail-flow',
        Area = 'external-access',
        ResourceType = 'Domain',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1114.003', 'T1048', 'T1567'),
        Control = 'cisa-scuba:MS.EXO.1.1',
        Service = 'ExchangeOnline',
        Author = 'soulemike',
        Contributor = ('merill', 'raidoo9')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Case-insensitive exact remote domain names where automatic forwarding is approved; '*' is never allowed.
        [string[]] $AllowedForwardingDomains = @()
    )

    $domains = @(Get-MtExo -Request RemoteDomain)
    if ($domains.Count -eq 0) {
        throw 'Get-RemoteDomain did not return any remote domains.'
    }

    $configuredAllowedForwardingDomains = @(
        $AllowedForwardingDomains |
            Where-Object {
                -not [string]::IsNullOrWhiteSpace([string]$_) -and [string]$_ -cne '*'
            } |
            ForEach-Object { [string]$_ }
    )

    $domainResults = @(
        foreach ($domain in $domains) {
            if ($null -eq $domain) {
                throw 'Get-RemoteDomain returned a null remote domain.'
            }
            foreach ($propertyName in 'DomainName', 'AutoForwardEnabled') {
                if ($null -eq $domain.PSObject.Properties[$propertyName]) {
                    throw "A remote domain did not return the required $propertyName property."
                }
            }

            $domainName = [string]$domain.DomainName
            if ([string]::IsNullOrWhiteSpace($domainName)) {
                throw 'Get-RemoteDomain returned a remote domain without a domain name.'
            }
            if ($domain.AutoForwardEnabled -isnot [bool]) {
                throw "Remote domain '$domainName' did not return a Boolean AutoForwardEnabled value."
            }

            $automaticForwardingEnabled = $domain.AutoForwardEnabled
            $approved = $automaticForwardingEnabled -and
                $domainName -cne '*' -and
                $configuredAllowedForwardingDomains -contains $domainName
            $displayName = [string]$domain.Name
            if ([string]::IsNullOrWhiteSpace($displayName)) {
                $displayName = $domainName
            }

            [pscustomobject]@{
                Name                   = $displayName
                DomainName             = $domainName
                AutoForwardEnabled     = $automaticForwardingEnabled
                Approved               = $approved
                Passed                 = -not $automaticForwardingEnabled -or $approved
            }
        }
    )
    $failedDomains = @($domainResults | Where-Object { -not $_.Passed })
    $testResult = $failedDomains.Count -eq 0

    # Remote domain does not support deep link
    $portalLink = "https://admin.exchange.microsoft.com/#/remotedomains"
    if ($testResult) {
        $testResultMarkdown = "Well done. [Automatic forwarding]($portalLink) is disabled for all remote domains except specifically approved domains."
    }
    else {
        $testResultMarkdown = "One or more remote domains allow [automatic forwarding]($portalLink) without appearing in AllowedForwardingDomains."
    }

    $defaultDomainConfigured = $AllowedForwardingDomains -contains '*'
    $defaultDomainForwards = @(
        $domainResults |
            Where-Object { $_.DomainName -ceq '*' -and $_.AutoForwardEnabled }
    ).Count -gt 0
    if ($defaultDomainConfigured) {
        $defaultDomainWarning = '**Warning:** The default remote domain `*` cannot be approved. Remove `*` from AllowedForwardingDomains'
        if ($defaultDomainForwards) {
            $defaultDomainWarning += ' and disable automatic forwarding for the Default remote domain'
        }
        $testResultMarkdown += "`n`n$defaultDomainWarning."
    }

    $result = "| Name | Domain | Automatic forwarding | Test Result |`n"
    $result += "| --- | --- | --- | --- |`n"
    foreach ($item in $domainResults | Sort-Object -Property Name) {
        $itemResult = if ($item.Passed) { '✅ Pass' } else { '❌ Fail' }
        $itemState = if (-not $item.AutoForwardEnabled) {
            'Disabled'
        }
        elseif ($item.Approved) {
            'Enabled (approved)'
        }
        else {
            'Enabled (not approved)'
        }
        $result += "| [$(Get-MtSafeMarkdown $item.Name)]($portalLink) | $(Get-MtSafeMarkdown $item.DomainName) | $itemState | $itemResult |`n"
    }
    $testResultMarkdown += "`n`n$result"

    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
