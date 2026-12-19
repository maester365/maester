function Test-MtCisAllMembersMfaCapable {
    <#
    .SYNOPSIS
        Checks that every member user is registered for a method that can satisfy multifactor authentication.

    .DESCRIPTION
        Lists member users that are not MFA capable in the authentication methods registration report. The Microsoft Entra Connect synchronization account and agent users (Agent ID), which cannot register authentication methods, are ignored. Emergency access accounts are still checked, because Microsoft requires them to complete MFA, and are labelled in the result. A user without a usable second factor depends on the password alone.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.3.4, L1)

    .EXAMPLE
        Test-MtCisAllMembersMfaCapable

        Returns true if all member users are MFA capable.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.3.4
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.3.4',
        Title = 'Ensure all member users are ''MFA capable''',
        Product = 'entra',
        Feature = 'authentication-methods',
        Area = 'authentication',
        ResourceType = 'User',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1110.003'),
        Control = ('cis-m365:5.2.3.4', 'nist-800-53-r5:IA-2'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting. They are
        # labelled in the result, not skipped: Microsoft requires them to complete MFA at the admin portals.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    Write-Verbose 'Getting the user registration details report...'
    $filter = 'isMfaCapable eq false'
    $registrations = Invoke-MtGraphRequest -RelativeUri 'reports/authenticationMethods/userRegistrationDetails' -Filter $filter

    # Agent users (Agent ID) are member users that sign in with their parent agent identity's credentials and
    # cannot register authentication methods, so they can never be MFA capable (issue 3026). If they cannot be
    # read, they stay in the list: the check then fails on them rather than passing on data it never saw.
    $agentUserIds = @()
    try {
        $agentUserIds = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'users/microsoft.graph.agentUser' -Select @('id') -ErrorAction Stop | ForEach-Object { [string]$_.id })
    } catch {
        Write-Verbose "Could not read agent users: $($_.Exception.Message)"
    }
    $emergencyAccessIds = @()
    if (@($EmergencyAccessAccounts | Where-Object { $_ }).Count -gt 0) {
        # The labels are optional: if a configured account cannot be resolved, report without them.
        try {
            $emergencyAccess = @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts)
            $emergencyAccessIds = @($emergencyAccess | Where-Object { $_.Type -eq 'user' } | ForEach-Object { [string]$_.ObjectId })
            # Members of a configured emergency access group are labelled too.
            foreach ($group in ($emergencyAccess | Where-Object { $_.Type -eq 'group' })) {
                $emergencyAccessIds += @(Invoke-MtGraphRequest -RelativeUri "groups/$($group.ObjectId)/transitiveMembers" -Select 'id' -ErrorAction Stop | ForEach-Object { [string]$_.id })
            }
        } catch {
            Write-Verbose "Could not resolve the emergency access accounts: $($_.Exception.Message)"
        }
    }

    $notCapable = @($registrations | Where-Object {
            $_.userType -eq 'Member' -and
            $_.userDisplayName -notmatch 'On-Premises Directory Synchronization Service Account' -and
            [string]$_.id -notin $agentUserIds
        })
    $testResult = $notCapable.Count -eq 0

    $passText = 'All member users are registered for a method that can satisfy multifactor authentication.'
    $failText = "$($notCapable.Count) member user(s) are not MFA capable."

    $resultMd = "| User | Administrator | Result | Note |`n"
    $resultMd += "| --- | --- | --- | --- |`n"
    foreach ($user in ($notCapable | Sort-Object -Property isAdmin, userPrincipalName -Descending | Select-Object -First 50)) {
        $note = ''
        if ([string]$user.id -in $emergencyAccessIds) {
            $note = 'Emergency access account: Microsoft requires MFA for it at the admin portals, so register a passkey (FIDO2) or certificate-based authentication'
        }
        $resultMd += "| $(Get-MtSafeMarkdown -Text $user.userPrincipalName) | $($user.isAdmin) | ❌ Fail | $note |`n"
    }
    if ($notCapable.Count -gt 50) {
        $resultMd += "`nShowing 50 of $($notCapable.Count) users."
    }
    if ($testResult) {
        $resultMd = "| Member users that are not MFA capable | Result |`n| --- | --- |`n| 0 | ✅ Pass |`n"
    }

    if ($testResult) {
        $testResultMarkdown = "Well done. $passText`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$failText`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown -replace '%TestResult%', $resultMd

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
