function Test-MtCaAdditionalOrGrant {
    <#
    .SYNOPSIS
        Checks whether a Conditional Access policy offers an alternative outside builtInControls.

    .DESCRIPTION
        With OR, an authentication strength, terms of use, or a custom control can satisfy the grant
        on its own. With AND, none of them can replace a required built-in control.

    .PARAMETER GrantControls
        The grantControls object of a Conditional Access policy.

    .EXAMPLE
        Test-MtCaAdditionalOrGrant -GrantControls $policy.grantControls

        Returns true if an option outside builtInControls can satisfy the policy on its own.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $GrantControls
    )

    return $GrantControls.operator -eq 'OR' -and (
        $null -ne $GrantControls.authenticationStrength -or
        @($GrantControls.termsOfUse | Where-Object { $_ }).Count -gt 0 -or
        @($GrantControls.customAuthenticationFactors | Where-Object { $_ }).Count -gt 0
    )
}
