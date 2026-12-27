function Get-MtExoRestrictAccessPolicyAppId {
    <#
    .SYNOPSIS
    Returns the app IDs that Exchange Online application access policies with RestrictAccess apply to.

    .DESCRIPTION
    An application access policy with the RestrictAccess access right limits an app's mailbox permissions from
    Microsoft Entra ID to a set of mailboxes. This returns the app IDs those policies name, as strings. A policy
    created with -AppId * applies to every application and is returned as '*'. DenyAccess policies, and policies with
    no access right, are left out.

    When the tenant has no application access policies, Get-ApplicationAccessPolicy fails with an error that the
    object couldn't be found. That error is read as no policies in any language, because Exchange REST keeps the
    server exception type even when it localizes the message. Any other error is thrown, so a check never reads a
    policy list it could not get as an empty one.

    .EXAMPLE
    $restrictedAppIds = @(Get-MtExoRestrictAccessPolicyAppId)
    $isRestricted = '*' -in $restrictedAppIds -or [string]$servicePrincipal.AppId -in $restrictedAppIds

    Sets $isRestricted to whether a RestrictAccess policy applies to the service principal's app.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    try {
        $policies = @(Invoke-MtExoCommand -Command Get-ApplicationAccessPolicy)
    } catch {
        # Exchange REST preserves the server exception type even when its message is localized.
        $remoteException = $_.Exception.Data['RemoteException']
        $policyNotFound = $remoteException -and $remoteException.PSObject.Properties['TypeName'] -and
            $remoteException.TypeName -eq 'Microsoft.Exchange.Configuration.Tasks.ManagementObjectNotFoundException'
        if ($policyNotFound -or $_.Exception.Message -like "*couldn't be found*") {
            Write-Verbose -Message 'Get-MtExoRestrictAccessPolicyAppId: No application access policies were found.'
            return
        }
        throw
    }

    $policies | Where-Object { $_.AccessRight -eq 'RestrictAccess' } |
        ForEach-Object { @($_.AppId) } | Where-Object { $_ } | ForEach-Object { [string]$_ }
}
