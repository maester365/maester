function Test-MtAppImplicitGrantAccessToken {
    <#
    .SYNOPSIS
    Checks that no app registration allows access tokens through the implicit grant flow.

    .DESCRIPTION
    Reads every app registration and its implicit grant settings. When Access tokens (used for implicit flows)
    is turned on, the authorization endpoint can return an access token straight in the redirect URL, where it
    lands in the browser's address bar and history and within reach of any script on the page. Microsoft
    recommends against the implicit grant flow: single-page apps on MSAL.js 2.0 or later use the authorization
    code flow with PKCE instead. The Microsoft walkthroughs that test a user flow with https://jwt.ms turn this
    setting on and ask you to turn it off before the app goes to production. Nothing turns it off for you, and
    the app keeps working either way.

    The check fails when an app registration has access token issuance turned on. In the list of failing app
    registrations, redirect URIs that point to a token viewer (https://jwt.ms or https://jwt.io) are marked. ID
    tokens (used for implicit and hybrid flows) don't fail the check, because web apps that use the hybrid flow
    need them. App registrations that allow only ID tokens and redirect to a token viewer are listed separately
    as likely test leftovers.

    .EXAMPLE
    Test-MtAppImplicitGrantAccessToken

    Returns false and lists each app registration that allows access tokens through the implicit grant flow.

    .LINK
    https://maester.dev/docs/tests/MT.1289
    #>
    [MaesterTest(
        Id = 'MT.1289',
        Title = 'App registrations should not allow access tokens through the implicit grant flow.',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'Application',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1528',
        Control = ('nist-800-53-r5:SC-8', 'nist-800-53-r5:SC-23'),
        Service = 'Graph',
        Permission = 'Graph:Scope:Application.Read.All|Graph:Scope:Directory.Read.All',
        Author = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $GraphParameters = @{
        RelativeUri = 'applications'
        Select      = @('id', 'appId', 'displayName', 'web', 'spa')
    }
    $Apps = @(Invoke-MtGraphRequest @GraphParameters)

    $EntraPortalUrl = $__MtSession.AdminPortalUrl.Entra

    # The implicit grant settings belong to the whole app registration, so the tokens can reach any of its
    # web or single-page app redirect URIs.
    $GetRedirectUris = {
        param([object] $App)
        @(@($App.web.redirectUris) + @($App.spa.redirectUris) | Where-Object { $_ })
    }
    # Token viewers used as the redirect URI of a test app: https://jwt.ms in the Microsoft walkthroughs, and
    # https://jwt.io, which also reads the token from the URL fragment.
    $TokenViewerHosts = @('jwt.ms', 'jwt.io')
    $IsTokenViewer = {
        param([string] $Uri)
        $Parsed = $null
        [uri]::TryCreate($Uri, [UriKind]::Absolute, [ref] $Parsed) -and $Parsed.Host -in $TokenViewerHosts
    }

    $AccessTokenApps = @($Apps | Where-Object { $_.web.implicitGrantSettings.enableAccessTokenIssuance -eq $true })
    $TestLeftovers = @($Apps | Where-Object {
            $_.web.implicitGrantSettings.enableAccessTokenIssuance -ne $true -and
            $_.web.implicitGrantSettings.enableIdTokenIssuance -eq $true -and
            @(& $GetRedirectUris $_ | Where-Object { & $IsTokenViewer $_ }).Count -gt 0
        })

    $GetAppTable = {
        param([object[]] $AppList)
        $Table = "`n`n| App registration | ID tokens | Redirect URIs |`n| --- | --- | --- |"
        foreach ($App in $AppList) {
            $Name = Get-MtSafeMarkdown $App.displayName
            $Link = "$($EntraPortalUrl)#view/Microsoft_AAD_RegisteredApps/ApplicationMenuBlade/~/Authentication/appId/$($App.appId)/isMSAApp~/false"
            $IdTokens = 'No'
            if ($App.web.implicitGrantSettings.enableIdTokenIssuance -eq $true) {
                $IdTokens = 'Yes'
            }
            $Uris = @(& $GetRedirectUris $App | ForEach-Object {
                    $Uri = Get-MtSafeMarkdown $_
                    if (& $IsTokenViewer $_) {
                        $Uri = "$Uri (token viewer)"
                    }
                    $Uri
                })
            $UriText = 'None'
            if ($Uris.Count -gt 0) {
                $UriText = $Uris -join ', '
            }
            $Table += "`n| [$Name]($Link) | $IdTokens | $UriText |"
        }
        return $Table
    }

    $LeftoverText = ''
    if ($TestLeftovers.Count -gt 0) {
        $LeftoverText = "`n`n$($TestLeftovers.Count) app registration(s) allow only ID tokens and redirect to a token viewer: " +
            "https://jwt.ms, which the Microsoft walkthroughs use to test a user flow, or https://jwt.io. ID tokens don't " +
            'fail this check, but if these app registrations were only set up for a test, delete them or turn off ' +
            '**ID tokens**.' +
            (& $GetAppTable $TestLeftovers)
    }

    if ($AccessTokenApps.Count -eq 0) {
        Add-MtTestResultDetail -Result ('Well done. No app registration allows access tokens through the implicit grant flow.' + $LeftoverText)
        return $true
    }

    $Result = "Found $($AccessTokenApps.Count) app registration(s) that allow access tokens through the implicit grant " +
        'flow. The authorization endpoint can return their access tokens in the redirect URL. Move single-page apps ' +
        'to the authorization code flow with PKCE, then turn off **Access tokens (used for implicit flows)** under ' +
        '**Authentication**. Delete app registrations that were only set up to test a user flow.' +
        (& $GetAppTable $AccessTokenApps)
    Add-MtTestResultDetail -Result ($Result + $LeftoverText)
    return $false
}
