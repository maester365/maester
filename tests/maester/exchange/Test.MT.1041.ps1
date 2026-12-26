function Test-MtExoOutlookAddin {
    <#
    .SYNOPSIS
    Checks if users installing Outlook add-ins is not allowed

    .DESCRIPTION
    This command checks if users are able to install add-ins for Outlook in Exchange Online.
    By default, users can install add-ins in their Microsoft Outlook Desktop client, allowing data
    access within the client application. Attackers exploit vulnerable or custom add-ins to access user data.

    .EXAMPLE
    Test-MtExoOutlookAddin

    Returns true if users are restricted from installing Outlook add-ins.

    .LINK
    https://maester.dev/docs/commands/Test-MtExoOutlookAddin
    #>
    [MaesterTest(
        Id = 'MT.1041',
        Title = 'Ensure users installing Outlook add-ins is not allowed',
        Product = 'exchange',
        Feature = 'outlook',
        Area = 'applications',
        ResourceType = 'Policy',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1137.006', 'T1114.002'),
        Control = ('nist-800-53-r5:CM-7', 'nist-800-53-r5:CM-11', 'secure-score:exo_outlookaddins'),
        Service = 'ExchangeOnline',
        Author = 'weyCC81',
        Contributor = ('bastienperez', 'SeerStaffing')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Getting Role Assignment Policies..."
    $portalLink_SecureScore = "$($__MtSession.AdminPortalUrl.Security)securescore"
    $addInRoles = @('My Custom Apps', 'My Marketplace Apps', 'My ReadWriteMailbox Apps')

    # Use the IsDefault flag, not the name: the default policy can be renamed, or another policy can be made the default.
    $defaultPolicy = @(Get-MtExo -Request RoleAssignmentPolicy) | Where-Object { $_.IsDefault -eq $true } | Select-Object -First 1
    if ($null -eq $defaultPolicy) {
        Add-MtTestResultDetail -Result 'The default role assignment policy was not returned, so the Outlook add-in roles could not be checked.'
        return $false
    }

    $policyName = Get-MtSafeMarkdown $defaultPolicy.Name
    $report = foreach ($role in $addInRoles) {
        [pscustomobject]@{ Role = $role; Assigned = @($defaultPolicy.AssignedRoles) -contains $role }
    }
    $testResult = @($report | Where-Object { $_.Assigned }).Count -eq 0

    $resultMd = "| Policy | Role | Assigned | Result |`n"
    $resultMd += "| --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $resultMd += "| $policyName | $($row.Role) | $($row.Assigned) | $(if ($row.Assigned) { '❌ Fail' } else { '✅ Pass' }) |`n"
    }

    if ($testResult) {
        $testResultMarkdown = "Well done. The default role assignment policy does not let users install Outlook add-ins.`n`n$resultMd"
    } else {
        $testResultMarkdown = "The default role assignment policy lets users install Outlook add-ins. See [Secure Score]($portalLink_SecureScore).`n`n$resultMd"
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
