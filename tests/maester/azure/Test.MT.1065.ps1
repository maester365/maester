function Test-MtVaultSoftDelete {
    <#
    .SYNOPSIS
    Checks if all Recovery Services Vaults have Soft Delete enabled

    .DESCRIPTION
    This test ensures that all Recovery Services Vaults have Soft Delete enabled
    by evaluating the `softDeleteFeatureState` property. Soft Delete protects backup
    data from accidental or malicious deletion and is a recommended security control.

    .EXAMPLE
    Test-MtVaultSoftDelete

    Returns true if all vaults have Soft Delete enabled.

    .LINK
    https://maester.dev/docs/commands/Test-MtVaultSoftDelete
    #>
    [MaesterTest(
        Id = 'MT.1065',
        Title = 'Ensure all Recovery Services Vaults have soft delete enabled',
        Product = 'azure',
        Feature = 'backup',
        Area = 'data-protection',
        ResourceType = 'AzureResource',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1490', 'T1485'),
        Control = 'nist-800-53-r5:CP-9',
        Service = 'Azure',
        Author = 'brianveldman',
        Contributor = 'l-gosling'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $nonCompliantVaults = @()
    $unreadableVaults = @()
    $resultsMarkdown = ""

    try {
        # Use Azure Resource Graph to get all Recovery Services Vaults across all subscriptions
        $query = "Resources | where type =~ 'Microsoft.RecoveryServices/vaults' | project id, name, resourceGroup, subscriptionId, location"
        $vaults = Invoke-MtAzureResourceGraphRequest -Query $query
    }
    catch {
        Add-MtTestResultDetail -SkippedBecause "Custom" -SkippedCustomReason "Failed to get Recovery Services Vaults" -SkippedError $_
        return $null
    }

    if (-not $vaults) {
        # No vault means nothing to evaluate. An empty list is not evidence that soft delete is on.
        Add-MtTestResultDetail -SkippedBecause NotApplicable -Result 'No Recovery Services vault was found in the subscriptions Maester can read.'
        return $null
    }

    Write-Verbose "Found $($vaults.Count) Recovery Services Vaults to check"

    foreach ($vault in $vaults) {
        try {
            $vaultName = $vault.name
            $vaultRg = $vault.resourceGroup
            $subId = $vault.subscriptionId

            # Get the vault configuration to check soft delete status
            $vaultConfig = Invoke-MtAzureRequest `
                -RelativeUri "/subscriptions/$subId/resourceGroups/$vaultRg/providers/Microsoft.RecoveryServices/vaults/$vaultName/backupconfig/vaultconfig" `
                -ApiVersion "2025-02-01"

            $softDeleteState = $vaultConfig.properties.softDeleteFeatureState

            if (-not $softDeleteState) {
                $softDeleteState = "Unknown"
            }

            if ($softDeleteState -notin @('Enabled', 'AlwaysON')) {
                $nonCompliantVaults += "- $vaultName (subscription: $subId, resource group: $vaultRg) has soft delete not enabled (state: $softDeleteState)"
            }
            else {
                $resultsMarkdown += "- $vaultName (subscription: $subId, resource group: $vaultRg) soft delete is enabled.`n"
            }
        }
        catch {
            # A vault that can't be read is not a compliant vault: keep it out of the compliant list.
            $unreadableVaults += "- $($vault.name) (subscription: $($vault.subscriptionId)): $($_.Exception.Message)"
            continue
        }
    }

    if ($unreadableVaults.Count -eq @($vaults).Count) {
        Add-MtTestResultDetail -SkippedBecause "Custom" -SkippedCustomReason "Could not read the backup configuration of any Recovery Services Vault:`n`n$($unreadableVaults -join "`n")"
        return $null
    }
    else {
        $testResult = $nonCompliantVaults.Count -eq 0 -and $unreadableVaults.Count -eq 0

        if ($testResult) {
            $testResultMarkdown = "All $($vaults.Count) Recovery Services Vaults have soft delete enabled.`n`n$resultsMarkdown"
        }
        else {
            $testResultMarkdown = ""
            if ($nonCompliantVaults.Count -gt 0) {
                $testResultMarkdown += "Some vaults do not have soft delete enabled:`n`n"
                $testResultMarkdown += ($nonCompliantVaults -join "`n")
                $testResultMarkdown += "`n`n"
            }
            if ($unreadableVaults.Count -gt 0) {
                $testResultMarkdown += "**Could not check:** the soft delete setting of these vaults could not be read, so they are not counted as compliant.`n`n"
                $testResultMarkdown += ($unreadableVaults -join "`n")
                $testResultMarkdown += "`n`n"
            }
            $testResultMarkdown += "**Compliant vaults:**`n$resultsMarkdown"
        }
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
