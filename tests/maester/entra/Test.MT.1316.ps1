function Test-MtFederatedTokenValidationPolicy {
    <#
    .SYNOPSIS
    Checks that the federated token validation policy blocks cross-domain token assertion when the tenant has federated domains.

    .DESCRIPTION
    When a Microsoft Entra ID tenant has federated domains, a compromised federated identity provider (IdP) can
    attempt to assert tokens for managed accounts or for accounts in another federated domain of the same tenant
    unless the federated token validation policy (`GET v1.0/policies/federatedTokenValidationPolicy`) enforces
    root-domain validation.

    The check is skipped as `NotApplicable` when the tenant has no verified federated domains. When federated domains
    exist, it passes when `validatingDomains.rootDomains` is set to `all`, when it is `allManagedAndEnumeratedFederated`
    covering every verified federated root domain, or when it is `enumerated` covering every verified managed and
    federated root domain in the tenant. If Microsoft Graph returns HTTP 404 (no explicit policy configured), the
    check returns `Investigate`.

    Learn more:
    https://learn.microsoft.com/graph/api/resources/federatedtokenvalidationpolicy

    .EXAMPLE
    Test-MtFederatedTokenValidationPolicy

    Returns true when the federated token validation policy blocks cross-domain token assertion across the tenant's
    domains, false when validation is disabled or incomplete, and nothing when the tenant has no federated domains.

    .LINK
    https://maester.dev/docs/tests/MT.1316
    #>
    [MaesterTest(
        Id = 'MT.1316',
        Title = 'Federated token validation policy blocks cross-domain token assertion.',
        Product = 'entra',
        Feature = 'hybrid-identity',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1606.002',
        Control = 'nist-800-53-r5:IA-8',
        Service = 'Graph',
        Author = 'igcasagra'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Reading tenant domains to check for verified federated domains.'
    $domains = @(Invoke-MtGraphRequest -RelativeUri 'domains')
    $verifiedDomains = @($domains | Where-Object { $_ -and $_.id -and $_.isVerified -ne $false })
    $federatedDomains = @($verifiedDomains | Where-Object { $_.authenticationType -eq 'Federated' })

    if ($federatedDomains.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable -Result 'This tenant has no verified federated domains, so federated token validation policy does not apply.'
        return $null
    }

    # validatingDomains.domainNames operates on root domains (subdomains inherit their root domain).
    $allVerifiedIds = @($verifiedDomains | ForEach-Object { [string]$_.id })
    $verifiedRootDomains = @($verifiedDomains | Where-Object {
            if ($null -ne $_.PSObject.Properties['isRoot']) {
                $_.isRoot -eq $true
            } else {
                $domainId = [string]$_.id
                $hasVerifiedParent = @($allVerifiedIds | Where-Object {
                        $_ -ne $domainId -and $domainId.EndsWith(".$_", [System.StringComparison]::OrdinalIgnoreCase)
                    }).Count -gt 0
                -not $hasVerifiedParent
            }
        })

    $federatedRootDomains = @($verifiedRootDomains | Where-Object { $_.authenticationType -eq 'Federated' } | ForEach-Object { [string]$_.id } | Sort-Object -Unique)
    if ($federatedRootDomains.Count -eq 0) {
        $federatedRootDomains = @($federatedDomains | ForEach-Object { [string]$_.id } | Sort-Object -Unique)
    }
    $managedRootDomains = @($verifiedRootDomains | Where-Object { $_.authenticationType -ne 'Federated' } | ForEach-Object { [string]$_.id } | Sort-Object -Unique)

    Write-Verbose 'Reading policies/federatedTokenValidationPolicy from Microsoft Graph v1.0.'
    try {
        $policy = Invoke-MtGraphRequest -RelativeUri 'policies/federatedTokenValidationPolicy' -ErrorAction Stop
    } catch {
        if (Test-MtGraphNotFoundError -ErrorRecord $_) {
            $displayFederated = ($federatedRootDomains | ForEach-Object { Get-MtSafeMarkdown $_ }) -join ', '
            $resultMarkdown = "Microsoft Graph returned HTTP 404 (Not Found) for ``policies/federatedTokenValidationPolicy``, indicating that no explicit federated token validation policy is configured in this tenant. Because Microsoft has tightened the default behavior, verify your tenant's effective federated token validation settings and configure an explicit policy if needed.`n`n"
            $resultMarkdown += "| Setting | Value |`n"
            $resultMarkdown += "| --- | --- |`n"
            $resultMarkdown += "| validatingDomains.rootDomains | ``Not configured (HTTP 404)`` |`n"
            $resultMarkdown += "| Verified federated root domains | $displayFederated |"
            Add-MtTestResultDetail -Result $resultMarkdown -Investigate
            return $null
        }
        throw
    }

    $validatingDomains = if ($policy) { $policy.validatingDomains } else { $null }
    $rootDomainsMode = if ($validatingDomains -and $validatingDomains.rootDomains) { [string]$validatingDomains.rootDomains } else { '' }
    $configuredDomains = if ($validatingDomains -and $validatingDomains.domainNames) {
        @($validatingDomains.domainNames | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { ([string]$_).Trim() } | Sort-Object -Unique)
    } else {
        @()
    }

    $passed = $false
    $uncoveredFederated = @()
    $uncoveredManaged = @()
    $detailReason = ''

    switch ($rootDomainsMode.ToLowerInvariant()) {
        'all' {
            $passed = $true
            $detailReason = 'Federated token validation is enforced for all managed and federated root domains (`rootDomains = all`).'
        }
        'allmanagedandenumeratedfederated' {
            $uncoveredFederated = @($federatedRootDomains | Where-Object { $_ -notin $configuredDomains })
            if ($uncoveredFederated.Count -eq 0) {
                $passed = $true
                $detailReason = 'Federated token validation covers all managed domains and every verified federated root domain (`rootDomains = allManagedAndEnumeratedFederated`).'
            } else {
                $detailReason = 'Federated token validation covers managed domains, but one or more verified federated root domains are missing from `domainNames`.'
            }
        }
        'enumerated' {
            $uncoveredFederated = @($federatedRootDomains | Where-Object { $_ -notin $configuredDomains })
            $uncoveredManaged = @($managedRootDomains | Where-Object { $_ -notin $configuredDomains })
            if ($uncoveredFederated.Count -eq 0 -and $uncoveredManaged.Count -eq 0) {
                $passed = $true
                $detailReason = 'Federated token validation explicitly covers every verified managed and federated root domain (`rootDomains = enumerated`).'
            } else {
                $detailReason = 'Federated token validation uses `enumerated`, but one or more verified root domains in the tenant are not listed in `domainNames`.'
            }
        }
        'allmanaged' {
            $uncoveredFederated = $federatedRootDomains
            $detailReason = 'Federated token validation is set to `allManaged`, which does not validate federated root domains against cross-domain token assertion.'
        }
        'allfederated' {
            $uncoveredManaged = $managedRootDomains
            $detailReason = 'Federated token validation is set to `allFederated`, which leaves managed domains unprotected from federated token assertion.'
        }
        'none' {
            $uncoveredFederated = $federatedRootDomains
            $uncoveredManaged = $managedRootDomains
            $detailReason = 'Federated token validation is disabled (`rootDomains = none`), allowing a federated IdP to assert tokens across domains.'
        }
        default {
            $uncoveredFederated = $federatedRootDomains
            $uncoveredManaged = $managedRootDomains
            $detailReason = if ($rootDomainsMode) {
                "Federated token validation returned an unrecognized ``rootDomains`` value (``$rootDomainsMode``)."
            } else {
                'Federated token validation policy does not configure `validatingDomains.rootDomains`.'
            }
        }
    }

    $displayMode = if ($rootDomainsMode) { $rootDomainsMode } else { 'Not configured' }
    $displayConfigured = if ($configuredDomains.Count -gt 0) { ($configuredDomains | ForEach-Object { Get-MtSafeMarkdown $_ }) -join ', ' } else { 'None' }
    $displayFederated = ($federatedRootDomains | ForEach-Object { Get-MtSafeMarkdown $_ }) -join ', '
    $uncoveredAll = @($uncoveredFederated + $uncoveredManaged | Sort-Object -Unique)
    $displayUncovered = if ($uncoveredAll.Count -gt 0) { ($uncoveredAll | ForEach-Object { Get-MtSafeMarkdown $_ }) -join ', ' } else { 'None' }

    $prefix = if ($passed) { "Well done. $detailReason" } else { $detailReason }
    $resultMarkdown = "$prefix`n`n"
    $resultMarkdown += "| Setting | Value |`n"
    $resultMarkdown += "| --- | --- |`n"
    $resultMarkdown += "| validatingDomains.rootDomains | ``$displayMode`` |`n"
    $resultMarkdown += "| validatingDomains.domainNames | $displayConfigured |`n"
    $resultMarkdown += "| Verified federated root domains | $displayFederated |`n"
    $resultMarkdown += "| Uncovered root domains | $displayUncovered |"

    Add-MtTestResultDetail -Result $resultMarkdown
    return $passed
}
