function Test-MtAdUserSpnDomainAdminDetails {
    <#
    .SYNOPSIS
    Provides detailed information about SPNs configured on members of Domain Admins.

    .DESCRIPTION
    This test retrieves all Service Principal Names (SPNs) configured on the user accounts
    that are members of Domain Admins, directly, through nested groups or through their
    primary group, and provides detailed information about each SPN.
    This includes the service class, host, and full SPN value for investigation.

    .EXAMPLE
    Test-MtAdUserSpnDomainAdminDetails

    Returns $true if no user member of Domain Admins has an SPN, $false otherwise.
    The test result lists each SPN on Domain Admins members with its service class and host.

    .LINK
    https://maester.dev/docs/commands/Test-MtAdUserSpnDomainAdminDetails
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Clarity in using plural')]
    [MaesterTest(
        Id = 'AD-SPN-13',
        Title = 'No domain admin accounts should have SPNs configured',
        Product = 'ad',
        Feature = 'service-principal-names',
        Area = 'privileged-access',
        ResourceType = 'User',
        Severity = 'Critical',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1558.003',
        Control = ('nist-800-53-r5:AC-6(5)', 'nist-800-53-r5:IA-5'),
        Service = 'ActiveDirectory',
        Permission = ('ActiveDirectory:Ldap:domainDNS:ReadProperty', 'ActiveDirectory:Ldap:group:ReadProperty', 'ActiveDirectory:Ldap:group.member:ReadProperty', 'ActiveDirectory:Ldap:user:ReadProperty'),
        Author = 'soulemike'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Starting Test-MtAdUserSpnDomainAdminDetails"

    # Get AD domain state data (uses cached data if available)
    $adState = Get-MtADDomainState -Categories @('Domain', 'Groups', 'Users')

    # If unable to retrieve AD data, skip the test
    if ($null -eq $adState) {
        Add-MtTestResultDetail -SkippedBecause NotConnectedActiveDirectory
        return $null
    }
    if ($null -eq $adState.Domain -or $null -eq $adState.Groups -or $null -eq $adState.Users) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Domain, group or user data is unavailable.'
        return $null
    }

    $testResultMarkdown = "Active Directory domain administrator SPN detailed analysis.`n`n"

    # Domain Admins is read by RID 512, with nested groups and primary group ID 512.
    $membership = Get-MtAdDomainAdminMember
    if ($membership.Problem) {
        Add-MtTestResultDetail -Result ($testResultMarkdown + "**🔍 Investigate**: $($membership.Problem)") -Investigate
        return $null
    }

    $domainAdmins = @($membership.Users)
    $notEvaluated = @($membership.NotEvaluated)
    $unresolved = @($membership.Unresolved)

    # Extract detailed SPN information from domain admin accounts. Every SPN is counted,
    # including one whose service class and host can't be parsed.
    $adminSpnDetails = @(foreach ($admin in $domainAdmins) {
            foreach ($spn in @($admin.ServicePrincipalName | Where-Object { $_ })) {
                $serviceClass = ''
                $hostPart = ''
                if ([string]$spn -match '^(?<class>[^/]+)/(?<host>[^/:]+)') {
                    $serviceClass = $Matches['class']
                    $hostPart = $Matches['host']
                }

                [PSCustomObject]@{
                    SPN          = [string]$spn
                    ServiceClass = $serviceClass
                    Host         = $hostPart
                    IsFqdn       = $hostPart -like "*.*"
                    AdminAccount = $admin.SamAccountName
                    AdminSID     = $admin.Sid
                    Enabled      = $admin.Enabled
                }
            }
        })

    $totalAdminSpns = $adminSpnDetails.Count
    $adminsWithSpns = @($domainAdmins | Where-Object { @($_.ServicePrincipalName | Where-Object { $_ }).Count -gt 0 }).Count
    $totalDomainAdmins = $domainAdmins.Count

    # An SPN on a user member fails the test. Without one, a member that can't be resolved,
    # or a Domain Admins group with no user at all, leaves the result to investigate.
    $investigate = $false
    if ($totalAdminSpns -gt 0) {
        $testResult = $false
    } elseif ($unresolved.Count -gt 0 -or $totalDomainAdmins -eq 0) {
        $investigate = $true
        $testResult = $null
    } else {
        $testResult = $true
    }

    # Generate markdown results
    $result = "| Metric | Value |" + "`n"
    $result += "| --- | --- |" + "`n"
    $result += "| Domain Admin Accounts | $totalDomainAdmins |" + "`n"
    $result += "| Domain Admins with SPNs | $adminsWithSpns |" + "`n"
    $result += "| Total SPNs on Domain Admins | $totalAdminSpns |" + "`n"
    if ($notEvaluated.Count -gt 0) {
        $result += "| Members not evaluated | $($notEvaluated.Count) |" + "`n"
    }
    if ($unresolved.Count -gt 0) {
        $result += "| Unresolved members | $($unresolved.Count) |" + "`n"
    }

    if ($totalAdminSpns -gt 0) {
        $result += "`n**⚠️ Critical**: Domain administrator accounts have SPNs configured. These must be removed immediately." + "`n" + "`n"
        $result += "### Domain Admin SPN Details" + "`n" + "`n"
        $result += "| Account | SPN | Service Class | Host | FQDN |" + "`n"
        $result += "| --- | --- | --- | --- | --- |" + "`n"

        foreach ($spnDetail in $adminSpnDetails) {
            $fqdnStatus = if ($spnDetail.IsFqdn) { "Yes" } else { "No" }
            $result += "| $(Get-MtSafeMarkdown -Text $spnDetail.AdminAccount) | $(Get-MtSafeMarkdown -Text $spnDetail.SPN) | $(Get-MtSafeMarkdown -Text $spnDetail.ServiceClass) | $(Get-MtSafeMarkdown -Text $spnDetail.Host) | $fqdnStatus |" + "`n"
        }

        # Service class breakdown
        $serviceClassGroups = $adminSpnDetails | Group-Object ServiceClass | Sort-Object Count -Descending
        $result += "`n### Service Class Breakdown" + "`n" + "`n"
        $result += "| Service Class | Count |" + "`n"
        $result += "| --- | --- |" + "`n"
        foreach ($group in $serviceClassGroups) {
            $serviceClassName = if ($group.Name) { Get-MtSafeMarkdown -Text $group.Name } else { 'Not parsed' }
            $result += "| $serviceClassName | $($group.Count) |" + "`n"
        }
    } elseif ($totalDomainAdmins -eq 0) {
        $result += "`n**🔍 Investigate**: No user account was found in Domain Admins, directly, through nested groups or through primary group ID 512." + "`n"
    } elseif ($unresolved.Count -gt 0) {
        $result += "`n**🔍 Investigate**: No resolved Domain Admins user has an SPN, but some members could not be resolved and were not checked." + "`n"
    } else {
        $result += "`n**✅ Good**: No domain administrator accounts have SPNs configured." + "`n"
    }

    if ($notEvaluated.Count -gt 0) {
        $result += "`n### Members not evaluated" + "`n" + "`n"
        $result += "These Domain Admins members are not user accounts. This test reads the SPNs of user accounts only." + "`n" + "`n"
        $result += "| Member | Type |" + "`n"
        $result += "| --- | --- |" + "`n"
        foreach ($member in $notEvaluated) {
            $result += "| $(Get-MtSafeMarkdown -Text $member.Name) | $($member.Kind) |" + "`n"
        }
    }
    if ($unresolved.Count -gt 0) {
        $result += "`n### Unresolved members" + "`n" + "`n"
        $result += "These Domain Admins members could not be resolved to a user, a group or another known account type." + "`n" + "`n"
        $result += "| Member |" + "`n"
        $result += "| --- |" + "`n"
        foreach ($member in $unresolved) {
            $result += "| $(Get-MtSafeMarkdown -Text $member.DistinguishedName) |" + "`n"
        }
    }

    $testResultMarkdown += $result

    if ($investigate) {
        Add-MtTestResultDetail -Result $testResultMarkdown -Investigate
    } else {
        Add-MtTestResultDetail -Result $testResultMarkdown
    }

    return $testResult
}
