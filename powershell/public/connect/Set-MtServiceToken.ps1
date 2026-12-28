function Set-MtServiceToken {
    <#
    .SYNOPSIS
    Gives Maester an access token for Exchange Online, Security & Compliance, Teams or SharePoint Online, so it
    reads them over REST without their PowerShell module.

    .DESCRIPTION
    Maester can read Exchange Online and Security & Compliance settings by calling their admin REST API, the
    same API the ExchangeOnlineManagement module uses, and Teams policies through the configuration API the
    MicrosoftTeams module uses, and SharePoint Online tenant settings through the SharePoint admin REST API
    (_api/SPO.Tenant) instead of PnP.PowerShell, so no module or remote PowerShell session is needed.
    Set-MtServiceToken keeps the token for the session. Get-MtExo, Get-MtSpo and the Teams checks then send
    their reads over REST, and Test-MtConnection reports the service as connected.

    The token must be issued for the service's resource and carry an admin role that can read it. For
    Exchange Online and Security & Compliance in the global cloud the resource is https://outlook.office365.com,
    for example an app-only token from an app with the Exchange.ManageAsApp permission and an Exchange role
    assigned. For Teams it is 48ac35b8-9aa8-4d74-927d-1f4a14a0b239 (Skype and Teams Tenant Admin API), with
    the Teams Administrator or Global Reader role. For SharePoint Online it is the tenant's admin host, such as
    https://contoso-admin.sharepoint.com, for example an app-only token from an app with the SharePoint
    Sites.FullControl.All application permission, or a SharePoint Administrator's token.

    The token is kept in memory only, never written to disk or the report. Disconnect-Maester clears it.
    Maester does not renew it: call Set-MtServiceToken again with a new token before it expires.

    .PARAMETER Service
    The service the token is for: ExchangeOnline, SecurityCompliance, Teams or SharePointOnline.

    .PARAMETER AccessToken
    The access token, as a SecureString.

    .PARAMETER Organization
    The tenant's initial domain, such as contoso.onmicrosoft.com. Exchange routes each request by this
    domain. Required for ExchangeOnline and SecurityCompliance; not used for Teams. For SharePointOnline it names
    the admin host (contoso-admin.sharepoint.com); pass it or -EndpointUri.

    .PARAMETER Environment
    The cloud, as Connect-ExchangeOnline names it: O365Default, O365USGovGCCHigh, O365USGovDoD or O365China.
    Defaults to O365Default. For Teams the same names choose the commercial, GCC High, DoD or China host.

    .PARAMETER EndpointUri
    The service's host, such as https://aus01b.ps.compliance.protection.outlook.com. Use it when the default
    host for the environment is not the one your tenant answers on, or for SharePointOnline when the admin host
    is not named after the initial domain (https://contoso-admin.sharepoint.com).

    .EXAMPLE
    $token = ConvertTo-SecureString $exchangeToken -AsPlainText -Force
    Set-MtServiceToken -Service ExchangeOnline -AccessToken $token -Organization contoso.onmicrosoft.com
    Invoke-Maester

    Runs Maester with Exchange Online read over REST.

    .EXAMPLE
    Set-MtServiceToken -Service Teams -AccessToken (ConvertTo-SecureString $teamsToken -AsPlainText -Force)

    Reads Teams policies over REST, without the MicrosoftTeams module.

    .EXAMPLE
    Set-MtServiceToken -Service SharePointOnline -AccessToken $spoToken -EndpointUri https://contoso-admin.sharepoint.com

    Reads the SharePoint Online tenant settings over REST, without PnP.PowerShell.

    .LINK
    https://maester.dev/docs/commands/Set-MtServiceToken
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline')]
        [string] $Service,

        [Parameter(Mandatory)]
        [securestring] $AccessToken,

        [Parameter()]
        [ValidatePattern('^[A-Za-z0-9.-]+$')]
        [string] $Organization,

        [Parameter()]
        [ValidateSet('O365Default', 'O365USGovGCCHigh', 'O365USGovDoD', 'O365China')]
        [string] $Environment = 'O365Default',

        [Parameter()]
        [uri] $EndpointUri
    )

    if ($Service -in 'ExchangeOnline', 'SecurityCompliance' -and [string]::IsNullOrWhiteSpace($Organization)) {
        throw "-Organization is required for $Service`: pass the tenant's initial domain, such as contoso.onmicrosoft.com."
    }

    $plain = ConvertFrom-SecureString -SecureString $AccessToken -AsPlainText
    $claims = ConvertFrom-MtJwtPayload -Token $plain
    if (-not $claims -or [string]::IsNullOrWhiteSpace([string]$claims.tid)) {
        throw 'The access token has no tenant (tid claim). Pass an access token issued by Microsoft Entra ID.'
    }

    $baseUri = if ($EndpointUri) {
        if ($EndpointUri.Scheme -ne 'https') { throw 'EndpointUri must be an https address.' }
        $EndpointUri.GetLeftPart([System.UriPartial]::Authority)
    } else {
        Get-MtServiceEndpoint -Service $Service -Environment $Environment -Organization $Organization
    }

    Write-Verbose "Set-MtServiceToken: $Service on $baseUri for tenant $($claims.tid)"
    if (-not $PSCmdlet.ShouldProcess($Service, 'Keep the access token for REST reads')) { return }

    $expiresOn = if ($claims.exp) { [datetimeoffset]::FromUnixTimeSeconds([long]$claims.exp) } else { $null }
    if (-not $__MtSession.ServiceTokens) { $__MtSession.ServiceTokens = @{} }
    $__MtSession.ServiceTokens[$Service] = [pscustomobject]@{
        Service      = $Service
        AccessToken  = $AccessToken
        TenantId     = [string]$claims.tid
        Organization = $Organization
        BaseUri      = $baseUri
        ExpiresOn    = $expiresOn
        # The global Security & Compliance host redirects most tenants to a regional host; the first request finds it.
        ResolveRegion = ($Service -eq 'SecurityCompliance' -and -not $EndpointUri)
    }
    # Reads cached from another connection must not answer for this one.
    $__MtSession.ExoCache = @{}
    $__MtSession.OrcaCache = @{}
    $__MtSession.ServiceCache = @{}
    if ($Service -eq 'Teams') { $__MtSession.TeamsCache = @{} }
    if ($Service -eq 'SharePointOnline') { $__MtSession.SpoCache = @{} }
}
