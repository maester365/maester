function Test-MtCisCloudAdmin {
    <#
    .SYNOPSIS
    Checks if administrative role members are cloud-only

    .DESCRIPTION
    Ensure Administrative accounts are cloud-only
    CIS Microsoft 365 Foundations Benchmark v8.0.0 (1.1.1, L1)

    .EXAMPLE
    Test-MtCisCloudAdmin

    Returns true if no administrative role members are hybrid synced

    .LINK
    https://maester.dev/docs/commands/Test-MtCisCloudAdmin
    #>
    [MaesterTest(
        Id = 'CIS.M365.1.1.1',
        Title = 'Ensure Administrative accounts are cloud-only',
        Product = 'microsoft-365',
        RelatedProduct = 'entra',
        Feature = 'administrative-accounts',
        Area = 'privileged-access',
        ResourceType = 'User',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.002', 'T1078.004', 'T1556.007'),
        Control = ('cis-m365:1.1.1', 'nist-800-53-r5:AC-6(5)'),
        Service = 'Graph',
        Author = 'soulemike',
        Contributor = 'NZLostboy'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # List indirectly privileged users who would fail, without changing the result, from the IncludeIndirectlyPrivilegedUsers setting.
        [MaesterParameter(Setting = 'IncludeIndirectlyPrivilegedUsers')]
        [bool] $IncludeIndirectlyPrivilegedUsers = $true
    )

    Write-Verbose 'Getting administrative roles'
    $roles = Get-MtRole | Where-Object {
        $_.displayName -like '*Administrator*' -or $_.displayName -eq 'Global Reader'
    }

    Write-Verbose 'Getting the sync status of administrative role members'
    $users = @()
    $roleIds = @($roles.id)
    if ($roleIds.Count -gt 0) {
        $users = @(Get-MtRoleUserSyncStatus -RoleId $roleIds)
    }

    Write-Verbose 'Filtering users for onPremisesSyncEnabled'
    $result = @($users | Where-Object {
        $_.onPremisesSyncEnabled -eq $true
    })

    $testResult = $result.Count -eq 0

    $sortSplat = @{
        Property = @(
            @{
                Expression = 'onPremisesSyncEnabled'
                Descending = $true
            },
            @{
                Expression = 'displayName'
            }
        )
    }

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant has no hybrid-synced users in administrative roles:`n`n%TestResult%"
    } else {
        $testResultMarkdown = "Your tenant has one or more hybrid-synced users in administrative roles:`n`n%TestResult%"
    }

    $resultMd = "| Display Name | Cloud Only |`n"
    $resultMd += "| --- | --- |`n"
    foreach ($item in $users | Sort-Object @sortSplat) {
        $itemResult = '❌ Fail'
        if ($item.id -notin $result.id) {
            $itemResult = '✅ Pass'
        }
        $resultMd += "| $(Get-MtSafeMarkdown $item.displayName) | $($itemResult) |`n"
    }
    $testResultMarkdown = $testResultMarkdown -replace '%TestResult%', $resultMd

    # The benchmark's scope sets the result. Indirectly privileged users who would fail are listed without changing it.
    if ($IncludeIndirectlyPrivilegedUsers) {
        $indirect = Get-MtIndirectPrivilegedUser
        $indirectIds = @($indirect.Users.Keys | Where-Object { $_ -notin @($users.id) } | Sort-Object)
        if ($indirectIds.Count -gt 0) {
            $syncedIndirect = @(Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId $indirectIds -Select id, displayName, onPremisesSyncEnabled | Where-Object { $_.onPremisesSyncEnabled -eq $true })
            if ($syncedIndirect.Count -gt 0) {
                $testResultMarkdown += "`n`n#### Also effectively privileged`n`nThese hybrid-synced users hold no administrative role but can obtain one, so they are privileged users in practice. They do not change the result of this benchmark check.`n`n| Display Name | Privileged through |`n| --- | --- |`n"
                foreach ($item in $syncedIndirect | Sort-Object displayName) {
                    $testResultMarkdown += "| $(Get-MtSafeMarkdown $item.displayName) | $(Get-MtSafeMarkdown $indirect.Users[[string]$item.id].Summary) |`n"
                }
            }
        }
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
