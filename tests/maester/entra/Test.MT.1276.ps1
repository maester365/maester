function Test-MtEntraHardDeletionProtection {
    <#
    .SYNOPSIS
    Checks that the critical Entra objects in the Maester config have Hard Deletion Protection.

    .DESCRIPTION
    Takes the HardDeletionProtectedObjects setting as a parameter and checks that each listed
    user, group, application or service principal has isHardDeleteProtectionEnabled set to
    true. Protection is permanent once enabled, so Maester never guesses which objects are
    critical.

    The result is Failed when a listed object is not protected, is soft deleted or cannot be
    found. The result is Investigate when every listed object is protected but other objects in
    the tenant have protection and are not listed, because the config and the tenant then
    disagree. The test is skipped when nothing is listed: MT.1291 checks the emergency access
    accounts from the EmergencyAccessAccounts setting, and MT.1292 checks the Global Administrators with
    no configuration.

    Hard Deletion Protection is in preview and the property is only available in Microsoft
    Graph beta.

    .EXAMPLE
    Invoke-Maester -TestId MT.1276 -IncludePreview

    .LINK
    https://maester.dev/docs/tests/MT.1276
    #>
    [MaesterTest(
        Id = 'MT.1276',
        Title = 'Critical Entra objects should have Hard Deletion Protection enabled (Preview).',
        Product = 'entra',
        Feature = 'backup-and-recovery',
        Area = 'data-protection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1485', 'T1531'),
        Service = 'Graph',
        Lifecycle = 'Preview',
        Author = 'agnivesh'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        # The objects to check, from the HardDeletionProtectedObjects setting: a Type and an Id.
        [MaesterParameter(Setting = 'HardDeletionProtectedObjects')]
        [object[]] $HardDeletionProtectedObjects = @()
    )

    $ConfiguredObjects = @($HardDeletionProtectedObjects | Where-Object { $_ })
    if ($ConfiguredObjects.Count -eq 0) {
        # The list is opt-in. MT.1291 checks the emergency access accounts from EmergencyAccessAccounts, and
        # MT.1292 checks the Global Administrators with no configuration.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No objects are listed in the HardDeletionProtectedObjects setting. Add the critical objects you ' +
            'want to protect to check them. See ' +
            '[Hard Deletion Protection](https://maester.dev/docs/configuration/hard-deletion-protection).'
        )
        return $null
    }
    $Protected = @(Get-MtEntraHardDeletionProtectedObject)

    # An entry listed twice counts once. When the two lookups disagree, the failure wins.
    $RowIndex = @{}
    $Rows = [System.Collections.Generic.List[object]]::new()
    foreach ($Configured in $ConfiguredObjects) {
        $Row = Get-MtEntraHardDeletionObjectStatus -Configured $Configured
        $Key = "$($Row.Type)|$($Row.Id)"
        if (-not $RowIndex.ContainsKey($Key)) {
            $RowIndex[$Key] = $Rows.Count
            $Rows.Add($Row)
        } elseif ($Rows[$RowIndex[$Key]].Status -eq 'Protected' -and $Row.Status -ne 'Protected') {
            $Rows[$RowIndex[$Key]] = $Row
        }
    }

    $Unlisted = @($Protected | Where-Object { -not $RowIndex.ContainsKey("$($_.Type)|$($_.Id)") })
    $UnlistedTable = ''
    if ($Unlisted.Count -gt 0) {
        $UnlistedTable = "`n`n$($Unlisted.Count) other object(s) have Hard Deletion Protection " +
            "in Microsoft Entra but are not listed in the Maester config:`n`n" +
            (Format-MtEntraHardDeletionTable -InputObject $Unlisted `
                -StateProperty State -StateHeading State)
    }

    $Failing = @($Rows | Where-Object { $_.Status -ne 'Protected' })
    if ($Failing.Count -gt 0) {
        $Result = "$($Failing.Count) of $($Rows.Count) listed object(s) do not have Hard " +
            "Deletion Protection enabled, or are deleted or missing.`n`n" +
            (Format-MtEntraHardDeletionTable -InputObject $Failing `
                -StateProperty Status -StateHeading Status)
        Add-MtTestResultDetail -Result ($Result + $UnlistedTable)
        return $false
    }

    if ($Unlisted.Count -gt 0) {
        $Result = "All $($Rows.Count) listed object(s) have Hard Deletion Protection enabled. " +
            'Check whether the other protected objects below belong in the Maester config.' +
            $UnlistedTable
        Add-MtTestResultDetail -Investigate -Result $Result
        return $null
    }

    Add-MtTestResultDetail -Result (
        "Well done. All $($Rows.Count) listed object(s) have Hard Deletion Protection enabled."
    )
    return $true
}
