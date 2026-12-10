function Test-MtGuestLocalCredential {
    <#
    .SYNOPSIS
    Checks that guest users sign in with their own identity, not with local credentials.

    .DESCRIPTION
    Reads every guest user with its identities. A guest that signs in with its own identity through B2B
    collaboration has at least one federated identity: another Microsoft Entra organization (ExternalAzureAD),
    a Microsoft account, Google, Facebook, email one-time passcode (mail) or a SAML/WS-Fed identity provider.
    A guest whose identities list only the tenant's own sign-in name signs in with credentials the
    organization holds: a password set in Microsoft Entra ID, or an account synced from Active Directory.
    The partner's sign-in policies and offboarding never apply to those local guests, so their access does
    not end when they leave the partner organization.

    The check fails when an enabled guest has no federated identity. Disabled local guests are listed but
    do not fail the check. Pending invitations are left out, because a guest's identity is set only when the
    invitation is redeemed.

    .EXAMPLE
    Test-MtGuestLocalCredential

    Returns false and lists each enabled guest that signs in with local credentials.

    .LINK
    https://maester.dev/docs/tests/MT.1288
    #>
    [MaesterTest(
        Id = 'MT.1288',
        Title = 'Guest users should sign in with their own identity, not local credentials.',
        Product = 'entra',
        Feature = 'external-identities',
        Area = 'authentication',
        ResourceType = 'User',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1078.004',
        Control = ('nist-800-53-r5:IA-8', 'nist-800-53-r5:AC-2'),
        Service = 'Graph',
        Permission = 'Graph:Scope:User.Read.All|Graph:Scope:Directory.Read.All',
        Author = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $GraphParameters = @{
        RelativeUri = 'users'
        Filter      = "userType eq 'Guest'"
        Select      = @('id', 'displayName', 'userPrincipalName', 'accountEnabled', 'externalUserState',
            'onPremisesSyncEnabled', 'identities')
    }
    $Guests = @(Invoke-MtGraphRequest @GraphParameters)

    # Until the invitation is redeemed, a guest's identities show only the tenant's own sign-in name,
    # whatever the guest will use. Pending invitations are left out.
    $PendingCount = @($Guests | Where-Object { $_.externalUserState -eq 'PendingAcceptance' }).Count
    $Evaluated = @($Guests | Where-Object { $_.externalUserState -ne 'PendingAcceptance' })
    if ($Evaluated.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    # Every identity provider other than the tenant itself is a federated identity: ExternalAzureAD,
    # MicrosoftAccount, google.com, facebook.com, mail (email one-time passcode) or a SAML/WS-Fed issuer.
    # A redeemed guest keeps the tenant's sign-in name beside it, so the check looks for a federated one.
    $LocalGuests = @($Evaluated | Where-Object {
            @($_.identities | Where-Object { $_.signInType -eq 'federated' }).Count -eq 0
        })
    $EnabledCount = @($Evaluated | Where-Object { $_.accountEnabled -ne $false }).Count
    $EnabledLocal = @($LocalGuests | Where-Object { $_.accountEnabled -ne $false })
    $DisabledLocal = @($LocalGuests | Where-Object { $_.accountEnabled -eq $false })

    $GetGuestTable = {
        param([object[]] $Users)
        $Table = "`n`n| Guest | User principal name | Account source |`n| --- | --- | --- |"
        foreach ($User in $Users) {
            $UserLink = Get-GraphObjectMarkdown -GraphObjects $User -GraphObjectType Users -AsPlainTextLink
            $Upn = Get-MtSafeMarkdown $User.userPrincipalName
            $Source = 'Cloud'
            if ($User.onPremisesSyncEnabled -eq $true) {
                $Source = 'Synced from Active Directory'
            }
            $Table += "`n| $UserLink | $Upn | $Source |"
        }
        return $Table
    }

    $DisabledText = ''
    if ($DisabledLocal.Count -gt 0) {
        $DisabledText = "`n`n$($DisabledLocal.Count) disabled guest(s) also sign in with local credentials. " +
            "They can't sign in while disabled and don't fail the check, but convert or delete them before " +
            'anyone enables them again.' + (& $GetGuestTable $DisabledLocal)
    }
    $PendingText = ''
    if ($PendingCount -gt 0) {
        $PendingText = "`n`n$PendingCount pending invitation(s) were not evaluated: a guest's identity is set " +
            'when the invitation is redeemed.'
    }

    if ($EnabledLocal.Count -eq 0) {
        $Result = 'Well done. No enabled guest signs in with local credentials.'
        if ($EnabledCount -gt 0) {
            $Result = "Well done. All $EnabledCount enabled guest(s) sign in with their own identity."
        }
        Add-MtTestResultDetail -Result ($Result + $DisabledText + $PendingText)
        return $true
    }

    $Result = "Found $($EnabledLocal.Count) enabled guest(s) that sign in with credentials your organization " +
        'holds instead of their own identity. Convert each one to B2B collaboration, then reset its local ' +
        'password to a random value.' + (& $GetGuestTable $EnabledLocal)
    Add-MtTestResultDetail -Result ($Result + $DisabledText + $PendingText)
    return $false
}
