function Test-MtEntraHardDeleteProtectedAction {
    <#
    .SYNOPSIS
    Checks that permanently deleting directory objects is a Conditional Access protected action.

    .DESCRIPTION
    Reads the microsoft.directory/deletedItems/delete permission and checks that it has a Conditional Access
    authentication context, and that at least one enabled Conditional Access policy targets that
    authentication context. An administrator then has to satisfy the policy, for example phishing-resistant
    multifactor authentication, before they can permanently delete a user, group or application from the
    recycle bin.

    The result is Failed when the permission has no authentication context, or when no enabled policy
    targets it. A policy that is off or in report-only mode is listed but does not count.

    .EXAMPLE
    Invoke-Maester -TestId MT.1293

    .LINK
    https://maester.dev/docs/tests/MT.1293
    #>
    [MaesterTest(
        Id = 'MT.1293',
        Title = 'Permanent deletion of directory objects should be a Conditional Access protected action.',
        Product = 'entra',
        Feature = 'roles',
        Area = 'data-protection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1485',
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # The resource action for the microsoft.directory/deletedItems/delete permission.
    $Action = Invoke-MtGraphRequest -ApiVersion 'beta' `
        -RelativeUri 'roleManagement/directory/resourceNamespaces/microsoft.directory/resourceActions/microsoft.directory-deletedItems-delete-delete' `
        -Select @('id', 'name', 'authenticationContextId', 'isAuthenticationContextSettable') -ErrorAction Stop
    $ContextId = [string]$Action.authenticationContextId

    if ([string]::IsNullOrWhiteSpace($ContextId)) {
        Add-MtTestResultDetail -Result (
            'Permanent deletion of directory objects (microsoft.directory/deletedItems/delete) is not a ' +
            'protected action: no Conditional Access authentication context is assigned to it.'
        )
        return $false
    }

    $Policies = @(Get-MtConditionalAccessPolicy | Where-Object {
            $ContextId -in @($_.conditions.applications.includeAuthenticationContextClassReferences)
        })
    $Enabled = @($Policies | Where-Object { $_.state -eq 'enabled' })

    $Table = ''
    if ($Policies.Count -gt 0) {
        $Table = "`n`n| Policy | State |`n| --- | --- |"
        foreach ($Policy in $Policies) {
            $Table += "`n| $(Get-MtSafeMarkdown -Text ([string]$Policy.displayName)) | $($Policy.state) |"
        }
    }

    if ($Enabled.Count -eq 0) {
        $Result = 'Permanent deletion of directory objects is assigned the authentication context ' +
            "$ContextId, but no enabled Conditional Access policy targets that authentication context, so " +
            'nothing is enforced. A policy that is off or in report-only mode does not protect the action.' + $Table
        Add-MtTestResultDetail -Result $Result
        return $false
    }

    Add-MtTestResultDetail -Result (
        'Well done. Permanent deletion of directory objects is a protected action. It is assigned the ' +
        "authentication context $ContextId, which $($Enabled.Count) enabled Conditional Access policy(ies) target." +
        $Table
    )
    return $true
}
