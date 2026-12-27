function Connect-MtServiceRest {
    <#
    .SYNOPSIS
    Signs in to Exchange Online, Security & Compliance, Teams and SharePoint Online with Maester's own sign-in,
    so Maester reads them over REST without their PowerShell modules. Used by Connect-Maester -UseRest.

    .DESCRIPTION
    A user signs in in the browser, or with a device code, with the public client IDs of the Exchange Online
    and Teams modules, so no app registration is needed. For SharePoint Online the user signs in with the app
    named by -SharePointClientId (the PnP app Connect-Maester already uses), or else the SharePoint Online
    Management Shell's public client. An app signs in with a certificate (client ID,
    tenant ID and a certificate with its private key). Each token goes to Set-MtServiceToken.

    Returns one result per service: Name, Status (Connected or Failed) and Details, for the connection summary.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline')]
        [string[]] $Service,

        [Parameter()]
        [ValidateSet('O365China', 'O365Default', 'O365GermanyCloud', 'O365USGovDoD', 'O365USGovGCCHigh')]
        [string] $Environment = 'O365Default',

        [Parameter()]
        [string] $TenantId,

        [Parameter()]
        [switch] $UseDeviceCode,

        # App-only sign-in: the app's client ID, with -Certificate and -TenantId.
        [Parameter()]
        [string] $ClientId,

        [Parameter()]
        [System.Security.Cryptography.X509Certificates.X509Certificate2] $Certificate,

        # The tenant's initial domain, for Exchange Online and Security & Compliance. Read from Microsoft Graph
        # when not given.
        [Parameter()]
        [string] $Organization,

        # The Security & Compliance host, when the tenant does not answer on the default one.
        [Parameter()]
        [uri] $ComplianceEndpointUri,

        # The SharePoint admin host, such as https://contoso-admin.sharepoint.com. Named after the initial domain
        # when not given.
        [Parameter()]
        [uri] $SharePointAdminUrl,

        # The app a user signs in to SharePoint Online with, such as the PnP app. Defaults to the SharePoint
        # Online Management Shell's public client.
        [Parameter()]
        [string] $SharePointClientId
    )

    # The Exchange Online module's client ID also serves Security & Compliance (Connect-IPPSSession).
    $publicClientIds = @{
        ExchangeOnline     = 'fb78d390-0c51-40cd-8e17-fdbfab77341b'
        SecurityCompliance = 'fb78d390-0c51-40cd-8e17-fdbfab77341b'
        Teams              = '12128f48-ec9e-42f0-b203-ea49fb6af367'
        SharePointOnline   = $(if ($SharePointClientId) { $SharePointClientId } else { '9bc3ab49-b65d-410a-85ad-de819febfddc' })
    }
    $displayNames = @{ ExchangeOnline = 'Exchange Online'; SecurityCompliance = 'Security & Compliance'; Teams = 'Microsoft Teams'; SharePointOnline = 'SharePoint Online' }
    $restEnvironment = if ($Environment -eq 'O365GermanyCloud') { 'O365Default' } else { $Environment }
    $loginHost = @{
        O365Default      = 'https://login.microsoftonline.com'
        O365USGovGCCHigh = 'https://login.microsoftonline.us'
        O365USGovDoD     = 'https://login.microsoftonline.us'
        O365China        = 'https://login.chinacloudapi.cn'
    }[$restEnvironment]

    if ($ComplianceEndpointUri -and ($ComplianceEndpointUri.Scheme -ne 'https' -or -not $ComplianceEndpointUri.IsAbsoluteUri)) {
        throw 'The Security & Compliance endpoint must be an https address.'
    }
    if ($SharePointAdminUrl -and ($SharePointAdminUrl.Scheme -ne 'https' -or -not $SharePointAdminUrl.IsAbsoluteUri)) {
        throw 'The SharePoint admin URL must be an https address.'
    }

    $appOnly = [bool]$Certificate
    if ($appOnly -and ([string]::IsNullOrWhiteSpace($ClientId) -or [string]::IsNullOrWhiteSpace($TenantId))) {
        throw 'App-only sign-in needs the app''s client ID and the tenant ID with the certificate.'
    }
    $authority = '{0}/{1}' -f $loginHost, $(if ($TenantId) { $TenantId } else { 'organizations' })
    $broker = Get-MtAuthBroker
    $account = $null

    foreach ($name in $Service) {
        # A sign-in that fails must not leave an earlier connection, perhaps to another tenant, answering reads.
        if ($__MtSession.ServiceTokens -and $__MtSession.ServiceTokens.ContainsKey($name)) {
            $__MtSession.ServiceTokens.Remove($name)
            $__MtSession.ServiceCache = @{}
            $__MtSession.ExoCache = @{}
            if ($name -eq 'Teams') { $__MtSession.TeamsCache = @{} }
            if ($name -eq 'SharePointOnline') { $__MtSession.SpoCache = @{} }
        }
        try {
            $graphTenant = $null
            if ($name -eq 'SharePointOnline' -and -not $SharePointAdminUrl -and -not $Organization) {
                # The admin host is named after the initial domain, so it is needed before the sign-in. Graph's is
                # right only for Graph's tenant, which -TenantId may name as a GUID or a domain, so the token's
                # tenant is checked against Graph's below instead of comparing -TenantId here.
                $graphContext = Get-MgContext -ErrorAction SilentlyContinue
                if ($graphContext) {
                    $Organization = Get-MtInitialDomain
                    $graphTenant = [string]$graphContext.TenantId
                }
                if (-not $Organization) {
                    throw 'Maester could not find the SharePoint admin host. Connect to Microsoft Graph too, or pass -SharePointAdminUrl https://contoso-admin.sharepoint.com.'
                }
            }
            $endpoint = if ($name -eq 'SecurityCompliance' -and $ComplianceEndpointUri) {
                $ComplianceEndpointUri.GetLeftPart([System.UriPartial]::Authority)
            } elseif ($name -eq 'SharePointOnline') {
                if ($SharePointAdminUrl) { $SharePointAdminUrl.GetLeftPart([System.UriPartial]::Authority) }
                else { Get-MtServiceEndpoint -Service $name -Environment $restEnvironment -Organization $Organization }
            } else {
                Get-MtServiceEndpoint -Service $name -Environment $restEnvironment
            }
            # Exchange Online and Security & Compliance tokens are for their host; Teams has one resource in
            # every cloud.
            $resource = if ($name -eq 'Teams') { '48ac35b8-9aa8-4d74-927d-1f4a14a0b239' } else { $endpoint }
            $scopes = [string[]]@("$resource/.default")

            $result = if ($appOnly) {
                $broker::AcquireAppTokenWithCertificate($ClientId, $authority, $scopes, $Certificate)
            } else {
                $broker::AcquireUserToken($publicClientIds[$name], $authority, $scopes, [bool]$UseDeviceCode, $account)
            }
            if (-not $account -and $result['Account']) { $account = $result['Account'] }

            $tokenParams = @{ Service = $name; AccessToken = (ConvertTo-MtSecureString -Text $result['AccessToken']) }
            $tokenParams['Environment'] = $restEnvironment
            # Security & Compliance keeps the global host unless the caller named one, so the first request finds
            # the tenant's regional host (Resolve-MtComplianceEndpoint).
            if ($name -eq 'ExchangeOnline' -or $name -eq 'SharePointOnline' -or ($name -eq 'SecurityCompliance' -and $ComplianceEndpointUri)) {
                $tokenParams['EndpointUri'] = $endpoint
            }
            if ($graphTenant -and [string](ConvertFrom-MtJwtPayload -Token $result['AccessToken']).tid -ne $graphTenant) {
                throw 'The SharePoint sign-in is for another tenant than Microsoft Graph. Pass -SharePointAdminUrl for that tenant.'
            }
            if ($name -in 'ExchangeOnline', 'SecurityCompliance') {
                if (-not $Organization) {
                    # Graph's initial domain is right only when Graph is signed in to the token's tenant.
                    $tokenTenant = [string](ConvertFrom-MtJwtPayload -Token $result['AccessToken']).tid
                    $graphContext = Get-MgContext -ErrorAction SilentlyContinue
                    if ($graphContext -and [string]$graphContext.TenantId -eq $tokenTenant) { $Organization = Get-MtInitialDomain }
                }
                if (-not $Organization) {
                    throw 'Maester could not find the tenant''s initial domain. Connect to Microsoft Graph too, or pass -RestOrganization contoso.onmicrosoft.com.'
                }
                $tokenParams['Organization'] = $Organization
            }
            Set-MtServiceToken @tokenParams
            [pscustomobject]@{ Name = "$($displayNames[$name]) (REST)"; Status = 'Connected'; Details = $(if ($appOnly) { "App $ClientId" } else { $result['Account'] }) }
        } catch {
            $message = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
            Write-Verbose "Maester could not sign in to $name`: $message"
            [pscustomobject]@{ Name = "$($displayNames[$name]) (REST)"; Status = 'Failed'; Details = ("$message" -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1) }
        }
    }
}
