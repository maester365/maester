function Test-MtAdUserSpnDomainAdminCount {
    <#
    .SYNOPSIS
    Counts SPNs configured on members of Domain Admins.

    .DESCRIPTION
    This test retrieves all Service Principal Names (SPNs) configured on the user accounts
    that are members of Domain Admins, directly, through nested groups or through their
    primary group. Domain admin accounts with SPNs are extremely high-risk targets for
    Kerberoasting attacks as they typically have the highest privileges.

    .EXAMPLE
    Test-MtAdUserSpnDomainAdminCount

    Returns $true if no user member of Domain Admins has an SPN, $false otherwise.
    The test result includes the count of SPNs on Domain Admins members.

    .LINK
    https://maester.dev/docs/commands/Test-MtAdUserSpnDomainAdminCount
    #>
    [MaesterTest(
        Id = 'AD-SPN-12',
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

    Write-Verbose "Starting Test-MtAdUserSpnDomainAdminCount"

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

    $testResultMarkdown = "Active Directory domain administrator SPN analysis.`n`n"

    # Domain Admins is read by RID 512, with nested groups and primary group ID 512.
    $membership = Get-MtAdDomainAdminMember
    if ($membership.Problem) {
        Add-MtTestResultDetail -Result ($testResultMarkdown + "**🔍 Investigate**: $($membership.Problem)") -Investigate
        return $null
    }

    $domainAdmins = @($membership.Users)
    $notEvaluated = @($membership.NotEvaluated)
    $unresolved = @($membership.Unresolved)

    # Extract SPNs from domain admin accounts
    $adminSpns = @($domainAdmins | ForEach-Object {
            $admin = $_
            @($admin.ServicePrincipalName | Where-Object { $_ }) | ForEach-Object {
                [PSCustomObject]@{
                    SPN          = $_
                    AdminAccount = $admin.SamAccountName
                    AdminSID     = $admin.Sid
                }
            }
        })

    $totalAdminSpns = $adminSpns.Count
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

    if ($totalDomainAdmins -gt 0) {
        $percentage = [Math]::Round(($adminsWithSpns / $totalDomainAdmins) * 100, 2)
        $result += "| Percentage with SPNs | $percentage% |" + "`n"
    }
    if ($notEvaluated.Count -gt 0) {
        $result += "| Members not evaluated | $($notEvaluated.Count) |" + "`n"
    }
    if ($unresolved.Count -gt 0) {
        $result += "| Unresolved members | $($unresolved.Count) |" + "`n"
    }

    if ($totalAdminSpns -gt 0) {
        $result += "`n**⚠️ Warning**: Domain administrator accounts have SPNs configured. This is a critical security risk for Kerberoasting attacks." + "`n" + "`n"
        $result += "### Domain Admin Accounts with SPNs" + "`n" + "`n"
        $result += "| Account | SPN Count |" + "`n"
        $result += "| --- | --- |" + "`n"

        $adminGroups = $adminSpns | Group-Object AdminAccount
        foreach ($group in $adminGroups) {
            $result += "| $(Get-MtSafeMarkdown -Text $group.Name) | $($group.Count) |" + "`n"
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
