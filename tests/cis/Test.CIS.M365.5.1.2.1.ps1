function Test-MtCisPerUserMfaDisabled {
    <#
    .SYNOPSIS
        Checks that legacy per-user MFA is disabled for every user.

    .DESCRIPTION
        Reads perUserMfaState for every user and fails when any user has per-user MFA enabled or enforced. CIS asks for
        MFA through Conditional Access instead, because security defaults and Conditional Access are not compatible with
        per-user MFA. The property is read from the user list, as the CIS audit describes; it is not documented on the
        user resource, so the test is skipped when Microsoft Graph does not return it.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.2.1, L1)

    .EXAMPLE
        Test-MtCisPerUserMfaDisabled

        Returns true if per-user MFA is disabled for every user.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.2.1
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.2.1',
        Title = 'Ensure ''Per-user MFA'' is disabled',
        Product = 'entra',
        Feature = 'authentication-methods',
        Area = 'authentication',
        ResourceType = 'User',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'None',
        Control = 'cis-m365:5.1.2.1',
        Service = 'Graph',
        Permission = ('Graph:Scope:User.Read.All|Graph:Scope:Directory.Read.All', 'Graph:Scope:Policy.Read.All'),
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting the per-user MFA state of every user...'
    $users = @(Invoke-MtGraphRequest -RelativeUri 'users' -Select id, displayName, userPrincipalName, perUserMfaState -QueryParameters @{ '$top' = '999' })
    if ($users.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'No users were returned, so the per-user MFA state could not be checked.'
        return $null
    }
    # perUserMfaState is not documented on the user resource. If Graph stops returning it, the state is unknown.
    if (-not @($users | Where-Object { $_.perUserMfaState }).Count) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Microsoft Graph did not return perUserMfaState for any user, so the per-user MFA state could not be checked.'
        return $null
    }

    $failing = @($users | Where-Object { $_.perUserMfaState -in 'enabled', 'enforced' } | Sort-Object userPrincipalName)
    # A user without a state, or with a state Maester does not know, can't be confirmed either way.
    $unknown = @($users | Where-Object { $_.perUserMfaState -notin 'disabled', 'enabled', 'enforced' })
    $testResult = $failing.Count -eq 0
    $investigate = $testResult -and $unknown.Count -gt 0

    if ($investigate) {
        $testResultMarkdown = "Per-user MFA is disabled for every user with a known state, but Microsoft Graph returned no or an unknown state for $($unknown.Count) of $($users.Count) users. Check them under **Per-user MFA** in the Microsoft Entra admin center."
    } elseif ($testResult) {
        $testResultMarkdown = "Well done. Per-user MFA is disabled for all $($users.Count) users."
    } else {
        $testResultMarkdown = "Per-user MFA is enabled or enforced for $($failing.Count) of $($users.Count) users. Require MFA with Conditional Access instead, then disable per-user MFA for these users.`n`n"
        $testResultMarkdown += "| User | User principal name | Per-user MFA |`n"
        $testResultMarkdown += "| --- | --- | --- |`n"
        $shown = 100
        foreach ($user in @($failing | Select-Object -First $shown)) {
            $testResultMarkdown += "| $(Get-MtSafeMarkdown ([string]$user.displayName)) | $(Get-MtSafeMarkdown ([string]$user.userPrincipalName)) | $($user.perUserMfaState) |`n"
        }
        if ($failing.Count -gt $shown) {
            $testResultMarkdown += "`n$($failing.Count - $shown) more users are not shown.`n"
        }
    }

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
