function Test-MtAppManagementRedirectUriRestriction {
    <#
    .SYNOPSIS
    Checks that the tenant's app management policy blocks wildcard and plain-HTTP redirect URIs on app registrations.

    .DESCRIPTION
    Reads the tenant default app management policy (GET beta/policies/defaultAppManagementPolicy) and its redirect
    URI restrictions (applicationRestrictions.redirectUris). A redirect URI, or reply URL, is where Microsoft Entra
    sends the authorization code or token after sign-in. A wildcard redirect URI matches every subdomain or path, so
    a dangling DNS record, an abandoned cloud site or a shared SaaS domain can receive the app's codes and tokens. A
    plain-HTTP redirect URI sends them without transport encryption. HTTP loopback addresses are the exception for
    desktop and mobile apps, because the response never leaves the device.

    The check passes when the policy is enabled and both of these restrictions are enforced (state enabled, not
    report mode):

    - Block redirect URIs with wildcards (uriWithWildcard), without the exception that allows wildcards in every path.
    - An HTTP block for web and single-page app redirect URIs: either Block redirect URI schemes (uriWithBlockedScheme)
      with http (or *) blocked and no exempt format that allows HTTP to a host other than a loopback address, or
      Require specific redirect URI schemes (uriWithoutAllowedScheme) with neither http nor * allowed for web and
      single-page apps.

    The scheme and domain restrictions only evaluate redirect URIs that are added or changed after they are turned
    on. When enforced, the wildcard restriction checks the whole redirect URI list each time an app's redirect URIs
    are updated, so an existing wildcard URI that no exception covers blocks saving those updates until it is removed. Neither removes existing redirect URIs. The result
    lists every redirect URI restriction, its exceptions, a creation-date scope that leaves older apps out, and any
    custom app management policy that turns a redirect URI restriction off or into report mode for the apps it is
    assigned to. Domain restrictions are shown but don't change the result.

    .EXAMPLE
    Test-MtAppManagementRedirectUriRestriction

    Returns true when wildcard and plain-HTTP redirect URIs are blocked on app registrations.

    .LINK
    https://maester.dev/docs/tests/MT.1313
    #>
    [MaesterTest(
        Id = 'MT.1313',
        Title = 'App management policy should block wildcard and plain-HTTP redirect URIs on app registrations.',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1528',
        Control = ('nist-800-53-r5:CM-6', 'nist-800-53-r5:SC-23'),
        Service = 'Graph',
        Permission = 'Graph:Scope:Policy.Read.All',
        Author = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Redirect URI restrictions are only returned by the beta endpoint.
    # Without -IncludeUnknownEnumMembers, Microsoft Graph returns report mode (audit) as unknownFutureValue.
    $Policy = Invoke-MtGraphRequest -RelativeUri 'policies/defaultAppManagementPolicy' -ApiVersion beta -IncludeUnknownEnumMembers
    $CustomPolicies = @(Invoke-MtGraphRequest -RelativeUri 'policies/appManagementPolicies' -ApiVersion beta -IncludeUnknownEnumMembers)

    $EntraPortalUrl = $__MtSession.AdminPortalUrl.Entra
    $PolicyPortalLink = "$($EntraPortalUrl)#view/Microsoft_AAD_RegisteredApps/AppPolicies.ReactView"
    $RedirectUris = $Policy.applicationRestrictions.redirectUris
    $PolicyEnabled = $Policy.isEnabled -eq $true

    $LoopbackHosts = @('localhost', '127.0.0.1', '[::1]')
    $IsLoopbackFormat = {
        param([string] $Format)
        $Parsed = $null
        if (-not [uri]::TryCreate($Format, [UriKind]::Absolute, [ref] $Parsed)) {
            return $false
        }
        $UriHost = $Parsed.Host.ToLowerInvariant()
        return ($UriHost -in $LoopbackHosts) -or $UriHost.EndsWith('.localhost')
    }
    $IsHttpFormat = {
        param([string] $Format)
        return $Format -match '^\s*http:'
    }
    # Each platform list adds to the global list.
    $GetValues = {
        param([object] $Restriction, [string] $Property, [string] $Platform)
        @(@($Restriction.$Property) + @($Restriction.$Platform.$Property) | Where-Object { $_ } | ForEach-Object { "$_".Trim() })
    }
    $GetMode = {
        param([object] $Restriction)
        switch ("$($Restriction.state)") {
            'enabled' { 'Enforced' }
            'audit' { 'Report only' }
            default { 'Off' }
        }
    }
    $FormatList = {
        param([object[]] $Values)
        # Code spans don't need Markdown escaping, but a backtick or pipe in a value would break the span or the table.
        $List = @($Values | Where-Object { $_ } | ForEach-Object { '`' + ("$_" -replace '[`\r\n]', '' -replace '\|', '\|') + '`' })
        if ($List.Count -eq 0) {
            return 'none'
        }
        return $List -join ', '
    }

    $Wildcard = $RedirectUris.uriWithWildcard
    $BlockedScheme = $RedirectUris.uriWithBlockedScheme
    $AllowedScheme = $RedirectUris.uriWithoutAllowedScheme
    $BlockedDomain = $RedirectUris.uriWithBlockedDomain
    $AllowedDomain = $RedirectUris.uriWithoutAllowedDomain

    $Problems = [System.Collections.Generic.List[string]]::new()
    $Notes = [System.Collections.Generic.List[string]]::new()

    if (-not $PolicyEnabled) {
        $Problems.Add('The tenant default app management policy is turned off, so none of its restrictions are evaluated.')
    }

    # Wildcards
    $WildcardPathsAllowed = $Wildcard.excludeFormats.excludeWildcardsInPath -eq $true
    if ("$($Wildcard.state)" -ne 'enabled') {
        if ("$($Wildcard.state)" -eq 'audit') {
            $Problems.Add('**Block redirect URIs with wildcards** is in report mode, so it logs but doesn''t block new wildcard redirect URIs.')
        } else {
            $Problems.Add('**Block redirect URIs with wildcards** is off.')
        }
    } elseif ($WildcardPathsAllowed) {
        $Problems.Add('**Block redirect URIs with wildcards** allows wildcards in every path (**Allow wildcards in all paths**). Remove that exception, or limit it to the hosts that need it.')
    }

    # Plain HTTP on web and single-page app redirect URIs
    $HttpBlockedFor = @{}
    $LoopbackExemptions = [System.Collections.Generic.List[string]]::new()
    foreach ($Platform in 'web', 'spa') {
        $BlockedOk = $false
        if ("$($BlockedScheme.state)" -eq 'enabled') {
            $Schemes = @(& $GetValues $BlockedScheme 'blockedSchemes' $Platform | ForEach-Object { $_.ToLowerInvariant() })
            $HttpExemptions = @(& $GetValues $BlockedScheme 'exemptFormats' $Platform | Where-Object { & $IsHttpFormat $_ })
            $NonLoopback = @($HttpExemptions | Where-Object { -not (& $IsLoopbackFormat $_) })
            $BlockedOk = (($Schemes -contains 'http') -or ($Schemes -contains '*')) -and $NonLoopback.Count -eq 0
            if ($BlockedOk) {
                foreach ($Exemption in $HttpExemptions) {
                    $LoopbackExemptions.Add("$Platform`: $Exemption")
                }
            }
        }
        $AllowedOk = $false
        if ("$($AllowedScheme.state)" -eq 'enabled') {
            $Allowed = @(& $GetValues $AllowedScheme 'allowedSchemes' $Platform | ForEach-Object { $_.ToLowerInvariant() })
            $AllowedOk = -not (($Allowed -contains 'http') -or ($Allowed -contains '*'))
        }
        $HttpBlockedFor[$Platform] = $BlockedOk -or $AllowedOk
    }
    $HttpGaps = @('web', 'spa' | Where-Object { -not $HttpBlockedFor[$_] })
    if ($HttpGaps.Count -gt 0) {
        $PlatformNames = @($HttpGaps | ForEach-Object { if ($_ -eq 'web') { 'web apps' } else { 'single-page apps' } })
        $Reason = 'Plain-HTTP redirect URIs aren''t blocked for ' + ($PlatformNames -join ' and ') + '. '
        if ("$($BlockedScheme.state)" -eq 'audit' -or "$($AllowedScheme.state)" -eq 'audit') {
            $Reason += 'A scheme restriction is in report mode, so it logs but doesn''t block them. '
        }
        $Reason += 'Enforce **Block redirect URI schemes** with `http` blocked, and exempt only loopback addresses for public client apps.'
        $Problems.Add($Reason)
    }
    if ($LoopbackExemptions.Count -gt 0) {
        $Notes.Add('HTTP loopback addresses are exempt for web or single-page app redirect URIs (' + (& $FormatList $LoopbackExemptions) + '). Loopback is meant for desktop and mobile apps; keep development redirect URIs in separate app registrations and exempt loopback only under **Public Client Applications**.')
    }

    # Creation-date scope and caller exclusions
    $Restrictions = [ordered]@{
        'Block redirect URIs with wildcards'      = $Wildcard
        'Block redirect URI schemes'              = $BlockedScheme
        'Require specific redirect URI schemes'   = $AllowedScheme
        'Block redirect URI domains'              = $BlockedDomain
        'Require specific redirect URI domains'   = $AllowedDomain
    }
    foreach ($Name in $Restrictions.Keys) {
        $Restriction = $Restrictions[$Name]
        if ((& $GetMode $Restriction) -eq 'Off') {
            continue
        }
        $After = $Restriction.restrictForAppsCreatedAfterDateTime
        if ($After) {
            $AfterDate = [datetime]::MinValue
            if ([datetime]::TryParse("$After", [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref] $AfterDate) -and $AfterDate.Year -gt 1) {
                $Notes.Add("**$Name** only applies to apps created after $($AfterDate.ToString('yyyy-MM-dd')). Apps created before then aren't covered.")
            }
        }
        $Actors = @($Restriction.excludeActors.customSecurityAttributes | Where-Object { $_ })
        if ($Actors.Count -gt 0) {
            $ActorText = @($Actors | ForEach-Object { "$($_.id) $($_.operator) $($_.value)" })
            $Notes.Add("**$Name** exempts callers with the custom security attribute " + (& $FormatList $ActorText) + '.')
        }
    }

    # Custom policies assigned to specific apps replace the tenant default for those apps.
    $Overrides = [System.Collections.Generic.List[string]]::new()
    foreach ($Custom in $CustomPolicies) {
        if ($Custom.isEnabled -ne $true) {
            continue
        }
        $CustomRedirect = $Custom.restrictions.applicationRestrictions.redirectUris
        if (-not $CustomRedirect) {
            continue
        }
        $Weakened = @(foreach ($Key in 'uriWithWildcard', 'uriWithBlockedScheme', 'uriWithoutAllowedScheme') {
                $State = "$($CustomRedirect.$Key.state)"
                if ($State -in 'disabled', 'audit') {
                    "$Key ($State)"
                }
            })
        if ($Weakened.Count -gt 0) {
            $Overrides.Add("$(Get-MtSafeMarkdown $Custom.displayName): " + ($Weakened -join ', '))
        }
    }
    if ($Overrides.Count -gt 0) {
        $Notes.Add("$($Overrides.Count) custom app management policy(ies) turn a redirect URI restriction off or into report mode for the apps they're assigned to: " + ($Overrides -join '; ') + '.')
    }

    # Settings table
    $Table = "`n`n| Restriction | Mode | Settings |`n| --- | --- | --- |"
    $Table += "`n| Block redirect URIs with wildcards | $(& $GetMode $Wildcard) | Path exceptions: " +
        $(if ($WildcardPathsAllowed) { 'all paths' } else { & $FormatList @($Wildcard.excludeFormats.excludeWildcardsInPathWithDomains) }) + ' |'
    $SchemeSettings = 'Blocked (global): ' + (& $FormatList @($BlockedScheme.blockedSchemes)) +
        '; blocked (web): ' + (& $FormatList @($BlockedScheme.web.blockedSchemes)) +
        '; blocked (SPA): ' + (& $FormatList @($BlockedScheme.spa.blockedSchemes)) +
        '; blocked (public client): ' + (& $FormatList @($BlockedScheme.publicClient.blockedSchemes)) +
        '; exempt (global): ' + (& $FormatList @($BlockedScheme.exemptFormats)) +
        '; exempt (web): ' + (& $FormatList @($BlockedScheme.web.exemptFormats)) +
        '; exempt (SPA): ' + (& $FormatList @($BlockedScheme.spa.exemptFormats)) +
        '; exempt (public client): ' + (& $FormatList @($BlockedScheme.publicClient.exemptFormats))
    $Table += "`n| Block redirect URI schemes | $(& $GetMode $BlockedScheme) | $SchemeSettings |"
    $Table += "`n| Require specific redirect URI schemes | $(& $GetMode $AllowedScheme) | Allowed (global): $(& $FormatList @($AllowedScheme.allowedSchemes)); web: $(& $FormatList @($AllowedScheme.web.allowedSchemes)); SPA: $(& $FormatList @($AllowedScheme.spa.allowedSchemes)); public client: $(& $FormatList @($AllowedScheme.publicClient.allowedSchemes)) |"
    $Table += "`n| Block redirect URI domains | $(& $GetMode $BlockedDomain) | Blocked (global): $(& $FormatList @($BlockedDomain.blockedDomains)); web: $(& $FormatList @($BlockedDomain.web.blockedDomains)); SPA: $(& $FormatList @($BlockedDomain.spa.blockedDomains)); public client: $(& $FormatList @($BlockedDomain.publicClient.blockedDomains)) |"
    $Table += "`n| Require specific redirect URI domains | $(& $GetMode $AllowedDomain) | Allowed (global): $(& $FormatList @($AllowedDomain.allowedDomains)); web: $(& $FormatList @($AllowedDomain.web.allowedDomains)); SPA: $(& $FormatList @($AllowedDomain.spa.allowedDomains)); public client: $(& $FormatList @($AllowedDomain.publicClient.allowedDomains)) |"

    $NoteText = ''
    if ($Notes.Count -gt 0) {
        $NoteText = "`n`n**Review:**`n`n" + (($Notes | ForEach-Object { "- $_" }) -join "`n")
    }
    $Footer = "`n`nThe scheme and domain restrictions only check redirect URIs that are added or changed after they're turned on. When enforced, the wildcard restriction checks an app's whole redirect URI list each time its redirect URIs are updated, so an existing wildcard URI that no exception covers stops those updates from saving until it is removed. Neither removes existing redirect URIs. To find wildcard and other unsafe redirect URIs that app registrations already have, run the Zero Trust Assessment pack (test ZTA.21885) or review **Authentication** on each app registration."

    if ($Problems.Count -eq 0) {
        Add-MtTestResultDetail -Result ("Well done. Your tenant's app management policy blocks new wildcard and plain-HTTP redirect URIs on app registrations." + $Table + $NoteText + $Footer)
        return $true
    }

    $Result = "Your tenant's app management policy doesn't block insecure redirect URIs on app registrations. Fix it in [Application policies]($PolicyPortalLink):`n`n" +
        (($Problems | ForEach-Object { "- $_" }) -join "`n") + $Table + $NoteText + $Footer
    Add-MtTestResultDetail -Result $Result
    return $false
}
