function Test-MtCaMfaForGuest {
    <#
    .Synopsis
    Checks if the tenant has at least one Conditional Access policy requiring multifactor authentication for all guest users.

    .Description
    MFA for all users Conditional Access policy can be used to require MFA for all guest users in the tenant.

    Learn more:
    https://aka.ms/CATemplatesGuest

    .Example
    Test-MtCaMfaForGuest

    .LINK
    https://maester.dev/docs/commands/Test-MtCaMfaForGuest
    #>
    [MaesterTest(
        Id = 'MT.1016',
        Title = 'At least one Conditional Access policy is configured to require MFA for guest access.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1078.004', 'T1110'),
        Control = ('nist-800-53-r5:IA-2(1)', 'nist-800-53-r5:AC-20'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'f-bader',
        Contributor = ('merill', 'SamErde')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    try {
        $policies = Get-MtConditionalAccessPolicy | Where-Object { $_.state -eq "enabled" }

        # Remove policies that only require MFA in response to elevated risk (password change or risk
        # remediation grant control, or scoped via user/sign-in risk conditions), as those are conditional
        # on Identity Protection risk detections rather than requiring MFA on every sign-in.
        $policies = $policies | Where-Object {
            $_.grantControls.builtInControls -notcontains 'passwordChange' -and
            $_.grantControls.builtInControls -notcontains 'riskRemediation' -and
            -not $_.conditions.userRiskLevels -and
            -not $_.conditions.signInRiskLevels
        }
        $policiesResult = New-Object System.Collections.ArrayList

        $GuestTypes = @( "internalGuest", "b2bCollaborationGuest", "b2bCollaborationMember", "b2bDirectConnectUser", "otherExternalUser", "serviceProvider" )

        $result = $false
        foreach ($policy in $policies) {
            try {
                # Check if all guest types are present in the policy
                $AllGuestTypesPresent = ( Compare-Object -ReferenceObject $GuestTypes -DifferenceObject ( $policy.conditions.users.includeGuestsOrExternalUsers.guestOrExternalUserTypes -split ',') -IncludeEqual -ExcludeDifferent -PassThru | Measure-Object | Select-Object -ExpandProperty Count ) -eq $GuestTypes.Count
            } catch {
                $AllGuestTypesPresent = $false
            }

            # Simplified logic for checking MFA requirements
            $RequiresMfa = $policy.grantControls.builtInControls -contains 'mfa' -or $policy.grantControls.authenticationStrength.requirementsSatisfied -contains 'mfa'
            # A policy for selected external tenants leaves the guests of every other tenant without MFA.
            $SelectedTenantsOnly = $policy.conditions.users.includeGuestsOrExternalUsers.externalTenants.membershipKind -eq 'enumerated'
            $AppliesToGuests = $policy.conditions.users.includeUsers -contains "GuestsOrExternalUsers" -or ($AllGuestTypesPresent -and -not $SelectedTenantsOnly)
            $AppliesToAllUsers = $policy.conditions.users.includeUsers -contains "All"
            $AppliesToAllApps = $policy.conditions.applications.includeApplications -contains "All"
            # Graph returns a guest exclusion in excludeGuestsOrExternalUsers, or as GuestsOrExternalUsers in excludeUsers.
            $ExcludesAnyGuests = $null -ne $policy.conditions.users.excludeGuestsOrExternalUsers -or $policy.conditions.users.excludeUsers -contains "GuestsOrExternalUsers"

            if ($RequiresMfa -and $AppliesToAllApps -and -not $ExcludesAnyGuests -and ($AppliesToGuests -or $AppliesToAllUsers)) {
                $result = $true
                $CurrentResult = $true
                $policiesResult.Add($policy) | Out-Null
            } else {
                $CurrentResult = $false
            }

            Write-Verbose "$($policy.displayName) - $CurrentResult"
        }

        if ( $result ) {
            $testResult = "The following Conditional Access policies require multi-factor authentication for guest accounts:`n`n%TestResult%"
        } else {
            $testResult = "No Conditional Access policy requires multi-factor authentication for guest accounts."
        }

        Add-MtTestResultDetail -Result $testResult -GraphObjects $policiesResult -GraphObjectType ConditionalAccess
        return $result
    } catch {
        Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        return $false
    }
}
