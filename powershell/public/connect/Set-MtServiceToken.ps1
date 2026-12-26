function Set-MtServiceToken {
    <#
    .SYNOPSIS
    Gives Maester an access token for Exchange Online or Security & Compliance, so it reads them over REST
    without their PowerShell module.

    .DESCRIPTION
    Maester can read Exchange Online and Security & Compliance settings by calling their admin REST API, the
    same API the ExchangeOnlineManagement module uses, so no module or remote PowerShell session is needed.
    Set-MtServiceToken keeps the token for the session. Get-MtExo then sends its reads over REST, and
    Test-MtConnection reports the service as connected.

    The token must be issued for the service's resource (https://outlook.office365.com for Exchange Online
    and Security & Compliance in the global cloud) and carry the Exchange admin role, for example an app-only
    token from an app with the Exchange.ManageAsApp permission and an Exchange role assigned.

    The token is kept in memory only, never written to disk or the report. Disconnect-Maester clears it.
    Maester does not renew it: call Set-MtServiceToken again with a new token before it expires.

    .PARAMETER Service
    The service the token is for: ExchangeOnline or SecurityCompliance.

    .PARAMETER AccessToken
    The access token, as a SecureString.

    .PARAMETER Organization
    The tenant's initial domain, such as contoso.onmicrosoft.com. Exchange routes each request by this
    domain.

    .PARAMETER Environment
    The Exchange Online environment, as Connect-ExchangeOnline names it. Defaults to O365Default.

    .PARAMETER EndpointUri
    The service's host, such as https://aus01b.ps.compliance.protection.outlook.com. Use it when the default
    host for the environment is not the one your tenant answers on.

    .EXAMPLE
    $token = ConvertTo-SecureString $exchangeToken -AsPlainText -Force
    Set-MtServiceToken -Service ExchangeOnline -AccessToken $token -Organization contoso.onmicrosoft.com
    Invoke-Maester

    Runs Maester with Exchange Online read over REST.

    .LINK
    https://maester.dev/docs/commands/Set-MtServiceToken
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance')]
        [string] $Service,

        [Parameter(Mandatory)]
        [securestring] $AccessToken,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9.-]+$')]
        [string] $Organization,

        [Parameter()]
        [ValidateSet('O365Default', 'O365USGovGCCHigh', 'O365USGovDoD', 'O365China')]
        [string] $Environment = 'O365Default',

        [Parameter()]
        [uri] $EndpointUri
    )

    $plain = ConvertFrom-SecureString -SecureString $AccessToken -AsPlainText
    $claims = ConvertFrom-MtJwtPayload -Token $plain
    if (-not $claims -or [string]::IsNullOrWhiteSpace([string]$claims.tid)) {
        throw 'The access token has no tenant (tid claim). Pass an access token issued by Microsoft Entra ID.'
    }

    $baseUri = if ($EndpointUri) {
        if ($EndpointUri.Scheme -ne 'https') { throw 'EndpointUri must be an https address.' }
        $EndpointUri.GetLeftPart([System.UriPartial]::Authority)
    } else {
        Get-MtServiceEndpoint -Service $Service -Environment $Environment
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
    }
    # Reads cached from another connection must not answer for this one.
    $__MtSession.ExoCache = @{}
    $__MtSession.OrcaCache = @{}
    $__MtSession.ServiceCache = @{}
}
