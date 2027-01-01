function Connect-Maester {
   <#
.SYNOPSIS
   Helper method to connect to Microsoft Graph using Connect-MgGraph with the required permission scopes as well as other services such as Azure, Exchange Online, and GitHub.

.DESCRIPTION
   Use this cmdlet to connect to Microsoft Graph and the Microsoft 365 services that Maester can assess. By default, it connects to Microsoft Graph. Use -Service All to connect to Microsoft 365 services, including Microsoft Graph, Azure, Exchange Online, Security & Compliance, Microsoft Teams, SharePoint Online, and Dataverse.

   Non-Microsoft 365 services such as Active Directory, Azure DevOps and GitHub are not included in -Service All and must be explicitly specified.

   When it finishes, Connect-Maester shows a summary table with the status of each service it tried (Connected, Skipped, Failed or Not installed) and a short detail. Use -Verbose to see the step-by-step messages for each connection.

   This command is completely optional if you are already connected to Microsoft Graph and other services using Connect-MgGraph with the required scopes.

   ```
   Connect-MgGraph -Scopes (Get-MtGraphScope)
   ```

.EXAMPLE
   Connect-Maester

   Connects only to Microsoft Graph by default.

.EXAMPLE
   Connect-Maester -Service Graph,Teams

   Connects to Microsoft Graph and Microsoft Teams.

.EXAMPLE
   Connect-Maester -Service Graph,GitHub -GitHubOrganization 'mycompany'

   Connects to Microsoft Graph and GitHub. GitHub sign-in is handled by Connect-MtGitHub using the Maester GitHub App device flow by default, including guided organization app install/approval when required. Automation can still use MAESTER_GITHUB_TOKEN or GH_TOKEN.

.EXAMPLE
   Connect-Maester -Service ActiveDirectory

   Validates connectivity to the current Active Directory domain. Active Directory must be explicitly selected and is not included in -Service All.

.EXAMPLE
   Connect-Maester -Service ActiveDirectory -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryTlsMode None -ActiveDirectoryForceUnencrypted

   Disables LDAP TLS and SASL sealing for an isolated test lab only, exposing directory queries and results. Both options are required; Auto never falls back to LDAP without TLS. Kerberos/NTLM exchange authentication tokens, not the plaintext password. Signing is left to platform policy and, if negotiated, protects integrity, not confidentiality. Unsupported protection opt-outs fail before a directory query.

.EXAMPLE
   Connect-Maester -Service ActiveDirectory -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryTlsMode None -ActiveDirectoryForceUnencrypted -ActiveDirectoryForceUnsigned

   Additionally disables SASL signing for an isolated test lab. Queries and results have neither confidentiality nor message integrity protection. The connection fails if client or DC policy prevents the requested opt-outs. Maester does not change host or DC policy. These settings affect LDAP, not SMB/SYSVOL or WinRM.

.EXAMPLE
   $credential = Get-Credential
   Connect-Maester -Service ActiveDirectory -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryCredential $credential -ActiveDirectoryAuthMode Basic -ActiveDirectoryTlsMode None -ActiveDirectoryForceUnencrypted -ActiveDirectoryAllowPlaintextPassword

   Explicitly permits a Basic/simple bind that transmits the username and password in plaintext to a server this connection does not authenticate. Queries and results are also plaintext and unsigned. Use only in an isolated test lab. An explicit server is required, but does not authenticate that server. Every reconnect sends the password again and repeats the warning. Do not use ForceUnsigned with Basic; simple binds have no SASL signing.

.EXAMPLE
   Connect-Maester -Service Graph,AzureDevOps -AzureDevOpsOrganization 'contoso'

   Connects to Microsoft Graph and the Azure DevOps organization 'contoso' for the Azure DevOps (AZDO) tests. The Azure DevOps connection needs the community ADOPS module (Install-Module ADOPS -Scope CurrentUser), which Maester does not install. When an Az context exists (for example after Connect-Maester -Service Azure), its access token is passed to Connect-ADOPS; otherwise Connect-ADOPS signs in interactively. The organization can also be set with AzureDevOpsOrganization in maester-config.json.

.EXAMPLE
   Connect-Maester -Service Azure,Graph

   Connects to Microsoft Graph and Azure.

.EXAMPLE
   Connect-Maester -Service Dataverse,Graph

   Connects to Microsoft Graph and the Dataverse API for Copilot Studio security tests. The Dataverse connection uses the Az.Accounts module. The Copilot Studio environment is auto-discovered via the Global Discovery Service, or can be explicitly set with DataverseEnvironmentUrl in maester-config.json.

.EXAMPLE
   Connect-Maester -UseDeviceCode

   Connects to Microsoft Graph and Azure using the device code flow. This will open a browser window to prompt for authentication.

.EXAMPLE
   Connect-Maester -SendMail

   Connects to Microsoft Graph with the Mail.Send scope.

.EXAMPLE
   Connect-Maester -SendTeamsMessage

   Connects to Microsoft Graph with the ChannelMessage.Send scope.

.EXAMPLE
   Connect-Maester -Privileged

   Connects to Microsoft Graph with additional privileged scopes such as **RoleEligibilitySchedule.ReadWrite.Directory** that are required for querying Global Administrator roles in Privileged Identity Management.

.EXAMPLE
   Connect-Maester -IncludePreview

   Connects to Microsoft Graph with the additional scopes required by preview tests.

.EXAMPLE
   Connect-Maester -Backup

   Connects to Microsoft Graph with the Maester scopes and the read permissions that Maester Backup (Backup-MtTenant) needs to read every enabled Microsoft Graph type of the backup catalogue. Only read permissions are requested.

.EXAMPLE
   Connect-Maester -Restore

   Connects to Microsoft Graph with the Maester scopes and the write permissions that a Maester Backup restore (Invoke-MtRestore) needs. Sign in as an admin: some restores, such as bringing back a deleted Conditional Access policy with its id, work only for a signed-in admin.

.EXAMPLE
   Connect-Maester -Environment USGov -AzureEnvironment AzureUSGovernment -ExchangeEnvironmentName O365USGovGCCHigh

   Connects to US Government environments for Microsoft Graph, Azure, and Exchange Online.

.EXAMPLE
   Connect-Maester -Environment USGovDoD -AzureEnvironment AzureUSGovernment -ExchangeEnvironmentName O365USGovDoD

   Connects to US Department of Defense (DoD) environments for Microsoft Graph, Azure, and Exchange Online.

.EXAMPLE
   Connect-Maester -Service Graph,ExchangeOnline,SecurityCompliance -Environment BleuCloud -ExchangeEnvironmentName O365Bleu -TenantId '00000000-0000-0000-0000-000000000000' -GraphClientId '00000000-0000-0000-0000-000000000000'

   Connects to the Bleu sovereign cloud (France) for Microsoft Graph, Exchange Online, and Security & Compliance. Bleu needs an app registration of your own for Microsoft Graph.

.EXAMPLE
   Connect-Maester -Environment China -AzureEnvironment AzureChinaCloud -ExchangeEnvironmentName O365China

   Connects to China environments for Microsoft Graph, Azure, and Exchange Online.

.EXAMPLE
   Connect-Maester -GraphClientId 'f45ec3ad-32f0-4c06-8b69-47682afe0216'

   Connects using a custom application with client ID f45ec3ad-32f0-4c06-8b69-47682afe0216

.EXAMPLE
   Connect-Maester -ClientTimeout 900

   Connects to Microsoft Graph with an HTTP client timeout of 900 seconds. This can be useful for long-running tests in large tenants.

.EXAMPLE
   Connect-Maester -Service Graph,SharePointOnline -SharePointClientId '<Client ID>'

   Connects to Microsoft Graph and SharePoint Online using the specified PnP app registration. The SharePoint admin URL is auto-discovered from the tenant's initial domain via the Graph API. Optionally, specify -SharePointAdminUrl to override the auto-discovered URL (e.g. for custom domain or government cloud tenants).

.EXAMPLE
   Connect-Maester -Service SharePointOnline -SharePointClientId 'f45ec3ad-32f0-4c06-8b69-47682afe0216' -SharePointAdminUrl 'https://contoso-admin.sharepoint.com'

   Connects to SharePoint Online using the specified client ID and admin URL.

.EXAMPLE
   Connect-Maester -Service Graph,CNT.GoogleWorkspace -ServiceSetting @{ 'CNT.GoogleWorkspace' = @{ Domain = 'contoso.com' } }

   Connects to Microsoft Graph and to the service of an installed Maester Pack, through the pack's connector. Get-MtConnector lists the services of the installed packs.

.EXAMPLE
   Connect-Maester -Service Graph,ExchangeOnline,SecurityCompliance,Teams -UseRest

   Preview. Connects to Microsoft Graph, then signs in to Exchange Online, Security & Compliance and Teams with Maester's own sign-in, so the tests read them over REST without the ExchangeOnlineManagement and MicrosoftTeams modules.

.EXAMPLE
   Connect-Maester -Service ExchangeOnline,Teams -UseRest -TenantId $tenantId -RestClientId $appId -RestCertificate $certificate -RestOrganization contoso.onmicrosoft.com

   Preview. Signs in as an app with a certificate, for automation. The app needs the Exchange.ManageAsApp permission and an Exchange role for Exchange Online, and a Teams role for Teams.

.EXAMPLE
   Connect-Maester -Service Graph,SharePointOnline -UseRest

   Preview. Reads the SharePoint Online tenant settings over the SharePoint admin REST API instead of PnP.PowerShell. The admin host is named after the tenant's initial domain; pass -SharePointAdminUrl when it is not. An app needs the SharePoint Sites.FullControl.All application permission.

.LINK
   https://maester.dev/docs/commands/Connect-Maester
#>
   [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Colors are beautiful')]
   [Alias('Connect-MtGraph', 'Connect-MtMaester')]
   [CmdletBinding()]
   param(
      # If specified, the cmdlet will include the scope to send email (Mail.Send).
      [switch] $SendMail,

      # If specified, the cmdlet will include the scope to send a channel message in Teams (ChannelMessage.Send).
      [switch] $SendTeamsMessage,

      # If specified, the cmdlet will include the scopes for read write API endpoints. This is currently required for querying Global Administrator roles in PIM.
      [switch] $Privileged,

      # If specified, the cmdlet will include scopes required by preview tests.
      [switch] $IncludePreview,

      # If specified, the cmdlet will include the read permissions that Maester Backup (Backup-MtTenant) needs to read the enabled Microsoft Graph types of the backup catalogue. Only read permissions are requested.
      [switch] $Backup,

      # If specified, the cmdlet will include the permissions that a Maester Backup restore (New-MtRestorePlan, Invoke-MtRestore) needs, which include write permissions. Use it only for the session that restores.
      [switch] $Restore,

      # If specified, the cmdlet will use the device code flow to authenticate to Graph and Azure.
      # This will open a browser window to prompt for authentication and is useful for non-interactive sessions and on Windows when SSO is not desired.
      [switch] $UseDeviceCode,

      # Preview. Reads Exchange Online, Security & Compliance, Teams and SharePoint Online over REST, without their
      # PowerShell modules: Maester signs in itself, in the browser or with -UseDeviceCode, with the modules' public
      # client IDs (for SharePoint Online, -SharePointClientId when given, else the SharePoint Online Management Shell's).
      # For app-only sign-in pass -RestClientId, -TenantId and -RestCertificate or -RestCertificateThumbprint.
      [switch] $UseRest,

      # With -UseRest: the client ID of the app that signs in with a certificate.
      [string] $RestClientId,

      # With -UseRest: the app's certificate, with its private key.
      [System.Security.Cryptography.X509Certificates.X509Certificate2] $RestCertificate,

      # With -UseRest: the thumbprint of the app's certificate in the CurrentUser or LocalMachine My store.
      [ValidatePattern('^[0-9A-Fa-f]{40}$')]
      [string] $RestCertificateThumbprint,

      # With -UseRest: the tenant's initial domain, such as contoso.onmicrosoft.com. Read from Microsoft Graph when not given.
      [string] $RestOrganization,

      # With -UseRest: the Security & Compliance host, when the tenant does not answer on the default one.
      [uri] $RestComplianceEndpointUri,

      # The environment to connect to. Default is Global. Supported values include BleuCloud, China, Germany, Global, USGov, USGovDoD.
      [ValidateSet('BleuCloud', 'China', 'Germany', 'Global', 'USGov', 'USGovDoD')]
      [string]$Environment = 'Global',

      # The Azure environment to connect to. Default is AzureCloud. Supported values include AzureChinaCloud, AzureCloud, AzureUSGovernment.
      [ValidateSet('AzureChinaCloud', 'AzureCloud', 'AzureUSGovernment')]
      [string]$AzureEnvironment = 'AzureCloud',

      # The Exchange environment to connect to. Default is O365Default. Supported values include O365Bleu, O365China, O365Default, O365GermanyCloud, O365USGovDoD, O365USGovGCCHigh.
      [ValidateSet('O365Bleu', 'O365China', 'O365Default', 'O365GermanyCloud', 'O365USGovDoD', 'O365USGovGCCHigh')]
      [string]$ExchangeEnvironmentName = 'O365Default',

      # The Teams environment to connect to. When omitted, it follows -ExchangeEnvironmentName: O365USGovGCCHigh uses
      # TeamsGCCH, O365USGovDoD uses TeamsDOD, O365China uses TeamsChina, and any other value uses the commercial cloud.
      [ValidateSet('TeamsChina', 'TeamsGCCH', 'TeamsDOD')]
      [string]$TeamsEnvironmentName = $null,

      # The services to connect to such as Active Directory, Azure, Azure DevOps, Dataverse (for Copilot Studio tests), EXO, GitHub, and SharePoint Online. Default is Graph. Active Directory, Azure DevOps and GitHub are not included in All and must be explicitly specified.
      # The service of an installed Maester Pack's connector, such as CNT.GoogleWorkspace, connects through that pack; pack services are never included in All.
      [string[]]$Service = 'Graph',

      # Settings for the connectors of Maester Packs, by service: @{ 'CNT.GoogleWorkspace' = @{ Domain = 'contoso.com' } }.
      # With one pack service in -Service, the settings can be given directly: @{ Domain = 'contoso.com' }. They win over
      # Connections.<Service> in maester-config.json and over MAESTER_<SERVICE>_<SETTING> environment variables.
      # Reconnecting clears the previous state for that pack service. If the attempt fails, check the settings and reconnect.
      [hashtable]$ServiceSetting = @{},

      # The Tenant ID to connect to, if not specified the sign-in user's default tenant is used.
      [string]$TenantId,

      # The Client ID of the app to connect to for Graph. If not specified, the default Graph PowerShell CLI enterprise app will be used. Reference on how to create an enterprise app: https://learn.microsoft.com/powershell/microsoftgraph/authentication-commands?view=graph-powershell-1.0#use-delegated-access-with-a-custom-application-for-microsoft-graph-powershell
      [string]$GraphClientId,

      # The Microsoft Graph HTTP client timeout in seconds. When omitted, the Microsoft Graph PowerShell SDK default is used.
      [double]$ClientTimeout,

      # The Client ID of the PnP Entra ID app for SharePoint Online. Required when Service includes SharePointOnline.
      # Use Register-PnPEntraIDAppForInteractiveLogin to create a dedicated app, or reuse an existing Maester app
      # registration by adding an http://localhost redirect URI and AllSites.FullControl delegated SharePoint permission.
      [string]$SharePointClientId,

      # The SharePoint admin center URL to connect to when using the SharePointOnline service (e.g. https://contoso-admin.sharepoint.com).
      # If not specified, the URL is auto-discovered from the tenant's initial domain via the Microsoft Graph API.
      [string]$SharePointAdminUrl,

      # The certificate thumbprint for app-only authentication to SharePoint Online.
      # Use together with -SharePointClientId and -TenantId for non-interactive/automation scenarios.
      # The certificate must be installed in the current user's certificate store.
      [string]$SharePointCertificateThumbprint,

      # The GitHub organization login name to connect to when Service includes GitHub.
      [string]$GitHubOrganization,

      # The Azure DevOps organization to connect to when Service includes AzureDevOps, as a name ('contoso') or URL ('https://dev.azure.com/contoso').
      # Falls back to AzureDevOpsOrganization in maester-config.json.
      [string]$AzureDevOpsOrganization,

      # The Active Directory forest DNS name to discover when Service includes ActiveDirectory.
      [object]$ActiveDirectoryForest,

      # The Active Directory domain DNS name to discover when Service includes ActiveDirectory.
      [object]$ActiveDirectoryDomain,

      # The Active Directory domain controller to connect to when Service includes ActiveDirectory.
      [object]$ActiveDirectoryServer,

      # The credential used for the Active Directory LDAP connection.
      [System.Management.Automation.PSCredential]$ActiveDirectoryCredential,

      # The authentication mode used for the Active Directory LDAP connection.
      [Alias('AuthMode')]
      [ValidateSet('Negotiate', 'Kerberos', 'Ntlm', 'Basic')]
      [string]$ActiveDirectoryAuthMode = 'Negotiate',

      # The TLS mode used for Active Directory LDAP. Auto tries LDAPS before StartTLS and never falls back to plaintext. None requires -ActiveDirectoryForceUnencrypted and disables TLS and SASL sealing for isolated test environments only.
      [Alias('TlsMode')]
      [ValidateSet('Auto', 'Ldaps', 'StartTls', 'None')]
      [string]$ActiveDirectoryTlsMode = 'Auto',

      # Acknowledge disabling both LDAP TLS and SASL sealing with -ActiveDirectoryTlsMode None. Queries and results lose confidentiality; SASL signing remains platform-dependent unless -ActiveDirectoryForceUnsigned is also given. Unsupported opt-outs fail closed. Intended for isolated test environments only.
      [switch]$ActiveDirectoryForceUnencrypted,

      # Explicitly disable SASL signing (message integrity). Requires TLS mode None and ForceUnencrypted, and is not valid with Basic. Fails if the provider or policy re-enables signing; Maester never changes host policy. Intended for isolated test environments only.
      [switch]$ActiveDirectoryForceUnsigned,

      # Additionally acknowledge sending the actual Basic/simple-bind username and password in plaintext, with unsigned queries and results. Requires TLS mode None, ForceUnencrypted, Basic authentication, an explicit server and a credential. Repeated binds transmit the password again. Intended for isolated test environments only.
      [switch]$ActiveDirectoryAllowPlaintextPassword,

      # Skip certificate validation for the Active Directory LDAP connection. Intended for test environments only.
      [switch]$ActiveDirectorySkipCertificateCheck
    )

   try {
      $requestedServices = Resolve-MtRequestedService -Service $Service -BuiltIn 'ActiveDirectory', 'All', 'Azure', 'AzureDevOps', 'Dataverse', 'ExchangeOnline', 'GitHub', 'Graph', 'SecurityCompliance', 'Teams', 'SharePointOnline'
   } catch {
      Write-Error -Message $_.Exception.Message -Category InvalidArgument
      return
   }
   $packServices = @($requestedServices.Pack)
   $Service = @($requestedServices.BuiltIn)
   # Keep successful connections across calls, independent of the summary for this call.
   # All runs the individual connection paths. REST tokens are cleared separately.
   function Add-ConnectedService ([string] $ServiceName) {
      if ($ServiceName -notin $__MtSession.Connections) {
         $__MtSession.Connections += $ServiceName
      }
   }

   $__MtSession.ConnectionSummary = @()

   # Record the outcome of each service so a single summary table can be shown at the end.
   # Step-by-step explanations go to the verbose stream; the table carries what the user needs to act on.
   $connectionSummary = [System.Collections.Generic.List[object]]::new()
   function Add-ConnectionResult ([string] $Name, [string] $Status, [string] $Details) {
      $connectionSummary.Add([PSCustomObject]@{ Service = $Name; Status = $Status; Details = $Details })
   }
   # A connector may have discovered config before the tenant was known. Load or refresh that config
   # for this tenant so settings in maester-config.json apply at connect time, while preserving any
   # config supplied by a test run (Invoke-Maester -Config, Invoke-MtTest).
   function Read-ConnectionConfig {
      if ($null -eq $__MtSession.MaesterConfig -or
         [object]::ReferenceEquals($__MtSession.MaesterConfig, $__MtSession.ConnectionConfig)) {
         $__MtSession.MaesterConfig = Resolve-MtRunConfig -Path (Get-Location).Path -TenantId $TenantId -WarningAction SilentlyContinue
         $__MtSession.ConnectionConfig = $__MtSession.MaesterConfig
      }
   }
   function Get-ErrorSummary ($ErrorRecord) {
      $message = if ($ErrorRecord.Exception) { $ErrorRecord.Exception.Message } else { "$ErrorRecord" }
      ("$message" -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
   }

   # Use an explicit module processing order so Microsoft Graph always connects before PnP.PowerShell.
   # This avoids relying on Get-ModuleImportOrder, which may reorder modules by bundled DLL version.
   # MaesterRest (Connect-Maester -UseRest) runs after Graph, which tells it the tenant's initial domain.
   $OrderedImport = @('Az.Accounts', 'ExchangeOnlineManagement', 'Microsoft.Graph.Authentication', 'MaesterRest', 'MicrosoftTeams', 'PnP.PowerShell')
   switch ($OrderedImport) {

      'Az.Accounts' {
         if ($Service -contains 'Azure' -or $Service -contains 'Dataverse' -or $Service -contains 'All') {
            Write-Verbose 'Connecting to Microsoft Azure'
            if ($Service -contains 'Azure' -or $Service -contains 'All') {
               $__MtSession.PowerPlatformConnection = $null
               $__MtSession.PowerPlatformCache = @{}
               $__MtSession.FabricConnection = $null
            }
            $azureConnected = $false
            try {
               # Skip Connect-AzAccount if there is already an active Az context
               # This preserves sessions from federated credentials, managed identity, or prior Connect-AzAccount calls
               $existingContext = Get-AzContext -ErrorAction SilentlyContinue
               # A tenant given as an ID can be compared with the context; a domain name cannot, so that context is kept.
               if ($existingContext -and $TenantId -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$' -and
                  $existingContext.Tenant.Id -and $existingContext.Tenant.Id -ne $TenantId) {
                  Write-Verbose "The existing Az context is for tenant '$($existingContext.Tenant.Id)', not '$TenantId'. Signing in to '$TenantId'."
                  $existingContext = $null
               } elseif ($existingContext -and $TenantId -and $existingContext.Tenant.Id -and $TenantId -ne $existingContext.Tenant.Id) {
                  Write-Verbose "-TenantId '$TenantId' cannot be compared with the existing Az context's tenant '$($existingContext.Tenant.Id)', so the context is kept."
               }
               if ($existingContext) {
                  Write-Verbose "Using existing Az context for account '$($existingContext.Account.Id)'"
               } else {
                  $azWarning = @()
                  if ($TenantId) {
                     Connect-AzAccount -SkipContextPopulation -UseDeviceAuthentication:$UseDeviceCode -Environment $AzureEnvironment -Tenant $TenantId -WarningAction SilentlyContinue -WarningVariable azWarning -ErrorAction Stop | Out-Null
                  } else {
                     Connect-AzAccount -SkipContextPopulation -UseDeviceAuthentication:$UseDeviceCode -Environment $AzureEnvironment -WarningAction SilentlyContinue -WarningVariable azWarning -ErrorAction Stop | Out-Null
                  }
                  if ($azWarning.Count -gt 0) {
                     foreach ($warning in $azWarning) {
                        Write-Verbose $warning.Message
                     }
                  }
                  $existingContext = Get-AzContext -ErrorAction SilentlyContinue
               }
               $azureConnected = $true
               $azureDetails = $existingContext.Account.Id
               if ($existingContext.Tenant.Id) {
                  $azureDetails += " (Tenant ID: $($existingContext.Tenant.Id))"
               }
               Add-ConnectedService 'Azure'
               Add-ConnectionResult -Name 'Azure' -Status 'Connected' -Details $azureDetails
            } catch [Management.Automation.CommandNotFoundException] {
               Write-Verbose 'The Azure PowerShell module is not installed. For more information see https://learn.microsoft.com/powershell/azure/install-azure-powershell'
               Add-ConnectionResult -Name 'Azure' -Status 'Not installed' -Details 'Run: Install-Module Az.Accounts -Scope CurrentUser'
            } catch {
               Write-Verbose "Failed to connect to Azure: $($_.Exception.Message)"
               Add-ConnectionResult -Name 'Azure' -Status 'Failed' -Details (Get-ErrorSummary $_)
            }

            if ($azureConnected -and ($Service -contains 'Azure' -or $Service -contains 'All')) {
               $powerPlatformEndpoints = @{
                  AzureCloud        = @{ ApiBaseUri = 'https://api.bap.microsoft.com'; ResourceUrl = 'https://service.powerapps.com/' }
                  AzureUSGovernment = @{ ApiBaseUri = 'https://high.api.bap.microsoft.us'; ResourceUrl = 'https://high.service.powerapps.us/' }
               }
               $powerPlatformEnvironment = [string]$existingContext.Environment.Name
               $powerPlatformEndpoint = $powerPlatformEndpoints[$powerPlatformEnvironment]
               try {
                  if (-not $powerPlatformEndpoint) {
                     throw "Power Platform is not supported in Azure environment '$powerPlatformEnvironment'."
                  }

                  $powerPlatformTokenParams = @{
                     ResourceUrl    = $powerPlatformEndpoint.ResourceUrl
                     AsSecureString = $true
                     ErrorAction    = 'Stop'
                  }
                  $azureTenantId = [string]$existingContext.Tenant.Id
                  if (-not [string]::IsNullOrWhiteSpace($azureTenantId)) {
                     $powerPlatformTokenParams.TenantId = $azureTenantId
                  }
                  $powerPlatformToken = Get-AzAccessToken @powerPlatformTokenParams
                  if (-not $powerPlatformToken.Token) {
                     throw 'The connected Azure context did not return a Power Platform access token.'
                  }

                  $__MtSession.PowerPlatformConnection = [pscustomobject]@{
                     Connected   = $true
                     AccessToken = $powerPlatformToken.Token
                     ExpiresOn   = $powerPlatformToken.ExpiresOn
                     TenantId    = $azureTenantId
                     Environment = $powerPlatformEnvironment
                     ApiBaseUri  = $powerPlatformEndpoint.ApiBaseUri
                     ResourceUrl = $powerPlatformEndpoint.ResourceUrl
                     DataSource  = 'Power Platform admin API'
                  }
                  Add-ConnectionResult -Name 'Power Platform admin API' -Status 'Connected' -Details $powerPlatformEndpoint.ApiBaseUri
               }
               catch {
                  $__MtSession.PowerPlatformConnection = [pscustomobject]@{
                     Connected     = $false
                     AccessToken   = $null
                     ExpiresOn     = $null
                     TenantId      = [string]$existingContext.Tenant.Id
                     Environment   = $powerPlatformEnvironment
                     ApiBaseUri    = if ($powerPlatformEndpoint) { $powerPlatformEndpoint.ApiBaseUri } else { $null }
                     ResourceUrl   = if ($powerPlatformEndpoint) { $powerPlatformEndpoint.ResourceUrl } else { $null }
                     DataSource    = 'Power Platform admin API'
                     FailureReason = $_.Exception.Message
                  }
                  Write-Verbose "Failed to obtain a Power Platform access token: $($_.Exception.Message)"
                  Add-ConnectionResult -Name 'Power Platform admin API' -Status 'Failed' -Details (Get-ErrorSummary $_)
               }
               $fabricEndpoints = @{
                  AzureCloud        = 'https://api.fabric.microsoft.com'
                  AzureUSGovernment = 'https://highapi.fabric.microsoft.us'
               }
               $fabricEnvironment = [string]$existingContext.Environment.Name
               $fabricEndpoint = $fabricEndpoints[$fabricEnvironment]
               try {
                  if ([string]::IsNullOrWhiteSpace($fabricEndpoint)) {
                     throw "Microsoft Fabric is not supported in Azure environment '$fabricEnvironment'."
                  }

                  $fabricTokenParams = @{
                     ResourceUrl  = $fabricEndpoint
                     AsSecureString = $true
                     ErrorAction  = 'Stop'
                  }
                  $azureTenantId = [string]$existingContext.Tenant.Id
                  if (-not [string]::IsNullOrWhiteSpace($azureTenantId)) {
                     $fabricTokenParams.TenantId = $azureTenantId
                  }
                  $fabricToken = Get-AzAccessToken @fabricTokenParams
                  if (-not $fabricToken.Token) {
                     throw 'The connected Azure context did not return a Microsoft Fabric access token.'
                  }

                  $__MtSession.FabricConnection = [pscustomobject]@{
                     Connected   = $true
                     AccessToken = $fabricToken.Token
                     ExpiresOn   = $fabricToken.ExpiresOn
                     TenantId    = $azureTenantId
                     Environment = $fabricEnvironment
                     ApiEndpoint = $fabricEndpoint
                     DataSource  = 'Microsoft Fabric admin API'
                  }
                  Add-ConnectionResult -Name 'Microsoft Fabric admin API' -Status 'Connected' -Details $fabricEndpoint
               }
               catch {
                  $__MtSession.FabricConnection = [pscustomobject]@{
                     Connected     = $false
                     AccessToken   = $null
                     ExpiresOn     = $null
                     TenantId      = [string]$existingContext.Tenant.Id
                     Environment   = $fabricEnvironment
                     ApiEndpoint   = $fabricEndpoint
                     DataSource    = 'Microsoft Fabric admin API'
                     FailureReason = $_.Exception.Message
                  }
                  Write-Verbose "Failed to obtain a Microsoft Fabric access token: $($_.Exception.Message)"
                  Add-ConnectionResult -Name 'Microsoft Fabric admin API' -Status 'Failed' -Details (Get-ErrorSummary $_)
               }
            }

            # Resolve, parse, and validate the Dataverse environment at connect time.
            # The resolved API base URL, resource URL, and environment ID are stored in
            # session variables for use by Get-MtAIAgentInfo at test time.
            if ($Service -contains 'Dataverse' -or $Service -contains 'All') {
               if (-not $azureConnected) {
                  Add-ConnectionResult -Name 'Dataverse' -Status 'Skipped' -Details 'Requires an Azure connection'
               } else {
                  $dataverseDiscoveryError = $null
                  try {
                     # Step 1: Determine the Dataverse environment URL (explicit config or auto-discover).
                     # Load maester-config.json first: in a new session no config has been read yet.
                     Read-ConnectionConfig
                     $dataverseUrl = Get-MtSetting -Name 'DataverseEnvironmentUrl'
                     if ([string]::IsNullOrEmpty($dataverseUrl)) {
                        Write-Verbose "No DataverseEnvironmentUrl configured. Auto-discovering via Global Discovery Service."
                        $dataverseUrl = Get-MtDataverseEnvironmentUrl
                     } else {
                        Write-Verbose "Using configured DataverseEnvironmentUrl: $dataverseUrl"
                     }
                  } catch {
                     $dataverseUrl = $null
                     $dataverseDiscoveryError = $_
                  }

                  if ($dataverseDiscoveryError) {
                     Write-Verbose "Dataverse environment discovery failed: $($dataverseDiscoveryError.Exception.Message)"
                     Add-ConnectionResult -Name 'Dataverse' -Status 'Failed' -Details (Get-ErrorSummary $dataverseDiscoveryError)
                  } elseif ([string]::IsNullOrEmpty($dataverseUrl)) {
                     Write-Verbose "No Dataverse environment found. Copilot Studio agent security tests will be skipped. Configure 'DataverseEnvironmentUrl' in maester-config.json GlobalSettings to specify an environment explicitly."
                     Add-ConnectionResult -Name 'Dataverse' -Status 'Skipped' -Details 'No environment found, set DataverseEnvironmentUrl in maester-config.json'
                  } else {
                     # Step 2: Normalize and parse the URL into resource URL and API base URL
                     $dataverseUrl = $dataverseUrl.TrimEnd('/')
                     if ($dataverseUrl -notmatch '^https?://') {
                        $dataverseUrl = "https://$dataverseUrl"
                     }

                     # Resource URL: environment host without '.api.' (used for token acquisition)
                     $resourceUrl = $dataverseUrl -replace '\.api\.', '.'
                     # API URL: insert .api. after the hostname prefix (used for OData calls)
                     # e.g. https://org5acae060.crm19.dynamics.com -> https://org5acae060.api.crm19.dynamics.com
                     $apiUrl = $resourceUrl -replace '(https://[^.]+)\.', '$1.api.'
                     $apiBase = "$apiUrl/api/data/v9.2"
                     $environmentId = $resourceUrl -replace 'https?://', ''

                     # Step 3: Validate token acquisition for the resolved environment
                     try {
                        $tokenResult = Get-AzAccessToken -ResourceUrl $resourceUrl -ErrorAction Stop
                        if ($tokenResult) {
                           Write-Verbose "Successfully obtained Dataverse access token for $resourceUrl"
                        }

                        # Store resolved values in session for Get-MtAIAgentInfo
                        $__MtSession.DataverseApiBase = $apiBase
                        $__MtSession.DataverseResourceUrl = $resourceUrl
                        $__MtSession.DataverseEnvironmentId = $environmentId
                        Add-ConnectedService 'Dataverse'
                        Add-ConnectionResult -Name 'Dataverse' -Status 'Connected' -Details $environmentId
                     } catch {
                        Write-Verbose "Failed to obtain Dataverse access token for '$resourceUrl'. Ensure the account has permissions to access the Copilot Studio environment via the Dataverse API. Error: $($_.Exception.Message)"
                        Add-ConnectionResult -Name 'Dataverse' -Status 'Failed' -Details "No access token for $environmentId`: $(Get-ErrorSummary $_)"
                     }
                  }
               }
            }
         }
      }

      'ExchangeOnlineManagement' {
         # With -UseRest, Exchange Online and Security & Compliance are signed in to in the MaesterRest step instead.
         if ($UseRest) { continue }
         $exchangeModuleInstalled = $true
         if ($Service -contains 'ExchangeOnline' -or $Service -contains 'All') {
            Write-Verbose 'Connecting to Microsoft Exchange Online'
            if ($UseDeviceCode -and $PSVersionTable.PSEdition -eq 'Desktop') {
               Write-Verbose 'The Exchange Online module in Windows PowerShell does not support device code flow authentication. Use the Exchange Online module in PowerShell 7.'
               Add-ConnectionResult -Name 'Exchange Online' -Status 'Skipped' -Details 'Device code sign-in needs PowerShell 7 for Exchange Online'
            } else {
               try {
                  if ($ExchangeEnvironmentName -eq 'O365Bleu') { Assert-MtModuleVersion -Command Connect-ExchangeOnline -Module ExchangeOnlineManagement -MinimumVersion 3.11.1 -Cloud Bleu }
                  if ( $UseDeviceCode ) {
                     Connect-ExchangeOnline -ShowBanner:$false -Device:$UseDeviceCode -ExchangeEnvironmentName $ExchangeEnvironmentName -ErrorAction Stop
                  } else {
                     Connect-ExchangeOnline -ShowBanner:$false -ExchangeEnvironmentName $ExchangeEnvironmentName -ErrorAction Stop
                  }
                  $exchangeUpn = Get-ConnectionInformation -ErrorAction SilentlyContinue |
                     Where-Object { $_.IsEopSession -ne $true -and $_.State -eq 'Connected' } |
                     Select-Object -ExpandProperty UserPrincipalName -Last 1 -ErrorAction SilentlyContinue
                  Add-ConnectedService 'ExchangeOnline'
                  Add-ConnectionResult -Name 'Exchange Online' -Status 'Connected' -Details $exchangeUpn
               } catch [Management.Automation.CommandNotFoundException] {
                  Write-Verbose 'The Exchange Online module is not installed. For more information see https://learn.microsoft.com/powershell/exchange/exchange-online-powershell-v2'
                  Add-ConnectionResult -Name 'Exchange Online' -Status 'Not installed' -Details 'Run: Install-Module ExchangeOnlineManagement -Scope CurrentUser'
                  $exchangeModuleInstalled = $false
               } catch {
                  Write-Verbose "Failed to connect to Exchange Online: $($_.Exception.Message)"
                  Add-ConnectionResult -Name 'Exchange Online' -Status 'Failed' -Details (Get-ErrorSummary $_)
               }
            }
         }

         if ($Service -contains 'SecurityCompliance' -or $Service -contains 'All') {
            $Environments = @{
               'O365Bleu'         = @{
                  ConnectionUri    = 'https://ps.compliance.protection.svc.sovcloud.fr/powershell-liveid/'
                  AuthZEndpointUri = 'https://login.sovcloud-identity.fr/organizations'
               }
               'O365China'        = @{
                  ConnectionUri    = 'https://ps.compliance.protection.partner.outlook.cn/powershell-liveid'
                  AuthZEndpointUri = 'https://login.chinacloudapi.cn/common'
               }
               'O365GermanyCloud' = @{
                  ConnectionUri    = 'https://ps.compliance.protection.outlook.com/powershell-liveid/'
                  AuthZEndpointUri = 'https://login.microsoftonline.com/common'
               }
               'O365Default'      = @{
                  ConnectionUri    = 'https://ps.compliance.protection.outlook.com/powershell-liveid/'
                  AuthZEndpointUri = 'https://login.microsoftonline.com/organizations'
               }
               # Microsoft documents the organizations endpoint for the US Government clouds:
               # https://learn.microsoft.com/powershell/exchange/connect-to-scc-powershell
               'O365USGovGCCHigh' = @{
                  ConnectionUri    = 'https://ps.compliance.protection.office365.us/powershell-liveid/'
                  AuthZEndpointUri = 'https://login.microsoftonline.us/organizations'
               }
               'O365USGovDoD'     = @{
                  ConnectionUri    = 'https://l5.ps.compliance.protection.office365.us/powershell-liveid/'
                  AuthZEndpointUri = 'https://login.microsoftonline.us/organizations'
               }
               Default            = @{
                  ConnectionUri    = 'https://ps.compliance.protection.outlook.com/powershell-liveid/'
                  AuthZEndpointUri = 'https://login.microsoftonline.com/organizations'
               }
            }
            Write-Verbose 'Connecting to Microsoft Security & Compliance PowerShell'
            $securityComplianceConnected = $false
            # Security & Compliance rides on the Exchange Online connection, so decide on whether Exchange
            # Online is actually connected, not on the -Service argument. The -Service terms short-circuit the
            # single-call path (Exchange Online was just attempted earlier in this same invocation); otherwise
            # Test-MtConnection reports the live session, so connecting in two steps (Exchange Online first,
            # Security & Compliance after) works too. #2467
            # Drop any cached session list so the check sees sessions connected since it was cached.
            $__MtSession.ExoCache.Remove('ConnectionInformation')
            $exchangeOnlineReady = $Service -contains 'ExchangeOnline' -or $Service -contains 'All' -or
               [bool](Test-MtConnection -Service ExchangeOnline -ErrorAction SilentlyContinue)
            if (-not $exchangeOnlineReady) {
               Write-Verbose 'The Security & Compliance module is dependent on the Exchange Online module. For more information see https://learn.microsoft.com/powershell/exchange/connect-to-scc-powershell'
               Add-ConnectionResult -Name 'Security & Compliance' -Status 'Skipped' -Details 'Requires an Exchange Online connection'
            } elseif ($UseDeviceCode) {
               # Connect-IPPSSession has no device code flow, so skipping is unavoidable. When the caller asked
               # for Security & Compliance (directly or through All) a warning makes the lost test coverage
               # visible instead of a single Skipped row that reads like "not applicable to this tenant". #2467
               Write-Verbose 'The Security & Compliance module does not support device code flow authentication.'
               Write-Warning 'Security & Compliance does not support device code sign-in (-UseDeviceCode); its tests will be skipped. Connect without -UseDeviceCode to include them.'
               Add-ConnectionResult -Name 'Security & Compliance' -Status 'Skipped' -Details 'Device code sign-in is not supported for Security & Compliance'
            } elseif (-not $exchangeModuleInstalled) {
               Add-ConnectionResult -Name 'Security & Compliance' -Status 'Not installed' -Details 'Run: Install-Module ExchangeOnlineManagement -Scope CurrentUser'
            } else {
               # Every attempt uses the endpoints of the chosen cloud, so a retry never falls back to Commercial.
               $securityComplianceEnvironment = if ($Environments.ContainsKey($ExchangeEnvironmentName)) { $Environments[$ExchangeEnvironmentName] } else { $Environments['Default'] }
               $securityComplianceParams = @{
                  ConnectionUri                   = $securityComplianceEnvironment.ConnectionUri
                  AzureADAuthorizationEndpointUri = $securityComplianceEnvironment.AuthZEndpointUri
                  BypassMailboxAnchoring          = $true
                  ShowBanner                      = $false
                  ErrorAction                     = 'Stop'
               }
               # Sign in as the user of the newest Exchange Online session: without a UPN, the Windows sign-in
               # broker (WAM) can time out. App-only sessions report a placeholder, OAuthUser@<organization>. #875
               $exchangeUpn = $null
               try {
                  $exchangeUpn = Get-ConnectionInformation -ErrorAction SilentlyContinue |
                     Where-Object { $_.IsEopSession -ne $true -and $_.State -eq 'Connected' } |
                     Select-Object -ExpandProperty UserPrincipalName -Last 1 -ErrorAction SilentlyContinue
               } catch [Management.Automation.CommandNotFoundException] {
                  # Exchange Online can be connected over REST (-UseRest) without the module. The sign-in below reports it.
                  Write-Verbose 'Get-ConnectionInformation is not available, so there is no Exchange Online UPN to sign in with.'
               }
               $signInAttempts = @(
                  if ($exchangeUpn -and $exchangeUpn -notlike 'OAuthUser@*') { @{ UserPrincipalName = $exchangeUpn } }
                  @{}
               )
               $securityComplianceError = $null
               foreach ($signIn in $signInAttempts) {
                  try {
                     if ($ExchangeEnvironmentName -eq 'O365Bleu') { Assert-MtModuleVersion -Command Connect-IPPSSession -Module ExchangeOnlineManagement -MinimumVersion 3.11.1 -Cloud Bleu }
                     Write-Verbose "Signing in to Security & Compliance $(if ($signIn.Count) { 'with the Exchange Online UPN' } else { 'without a UPN' })"
                     Connect-IPPSSession @securityComplianceParams @signIn
                     $securityComplianceConnected = $true
                     break
                  } catch {
                     Write-Verbose "Failed to connect to the Security & Compliance PowerShell: $($_.Exception.Message)"
                     # Report the first error; the verbose output has them all.
                     if (-not $securityComplianceError) { $securityComplianceError = $_ }
                     if ($_.Exception -is [Management.Automation.CommandNotFoundException]) { break }
                  }
               }
               if ($securityComplianceConnected) {
                  # The Exchange Online check above may have cached the session list before this connection existed.
                  $__MtSession.ExoCache.Remove('ConnectionInformation')
                  $securityComplianceUpn = Get-ConnectionInformation -ErrorAction SilentlyContinue |
                     Where-Object { $_.IsEopSession -eq $true -and $_.State -eq 'Connected' } |
                     Select-Object -ExpandProperty UserPrincipalName -Last 1 -ErrorAction SilentlyContinue
                  Add-ConnectedService 'SecurityCompliance'
                  Add-ConnectionResult -Name 'Security & Compliance' -Status 'Connected' -Details $securityComplianceUpn
               } elseif ($securityComplianceError.Exception -is [Management.Automation.CommandNotFoundException]) {
                  Write-Verbose 'The Exchange Online module is not installed. For more information see https://learn.microsoft.com/powershell/exchange/exchange-online-powershell-v2'
                  Add-ConnectionResult -Name 'Security & Compliance' -Status 'Not installed' -Details 'Run: Install-Module ExchangeOnlineManagement -Scope CurrentUser'
               } else {
                  Add-ConnectionResult -Name 'Security & Compliance' -Status 'Failed' -Details (Get-ErrorSummary $securityComplianceError)
               }
            }

            <# Fix for Get-AdminAuditLogConfig (#1045)
               Connect-IPPSSession imports a temporary PSSession module that breaks Get-AdminAuditLogConfig. This script
               block removes the broken function and re-imports the temporary PSSession module for EXO, which restores
               the working Get-AdminAuditLogConfig function.
            #>
            if ($securityComplianceConnected) {
               $ExchangeConnectionInformation = Get-ConnectionInformation
               if ($ExchangeConnectionInformation | Where-Object { $_.IsEopSession -eq $true -and $_.State -eq 'Connected' }) {
                  try {
                     # Remove the broken cmdlet and re-import the working EXO one.
                     Remove-Item -Path 'Function:\Get-AdminAuditLogConfig' -Force -ErrorAction SilentlyContinue
                     $ExchangeConnectionInformation | Where-Object { $_.IsEopSession -ne $true -and $_.State -eq 'Connected' } |
                     Select-Object -ExpandProperty ModuleName |
                     Import-Module -Function 'Get-AdminAuditLogConfig' > $null
                  } catch {
                     Write-Error "Failed to restore Get-AdminAuditLogConfig cmdlet: $($_.Exception.Message)"
                  }
               }
            }
         }
      }

      'Microsoft.Graph.Authentication' {
         if ($Service -contains 'Graph' -or $Service -contains 'All') {
            Write-Verbose 'Connecting to Microsoft Graph'
            try {
               if ($Environment -eq 'BleuCloud') { Assert-MtModuleVersion -Command Connect-MgGraph -Module Microsoft.Graph.Authentication -MinimumVersion 2.36.1 -Cloud Bleu }

               $scopes = Get-MtGraphScope -SendMail:$SendMail -SendTeamsMessage:$SendTeamsMessage `
                  -Privileged:$Privileged -IncludePreview:$IncludePreview -Backup:$Backup -Restore:$Restore

               $connectParams = @{
                  Scopes        = $scopes
                  NoWelcome     = $true
                  UseDeviceCode = $UseDeviceCode
                  Environment   = $Environment
               }

               if ($GraphClientId) {
                  $connectParams['ClientId'] = $GraphClientId
               }
               if ($TenantId) {
                  $connectParams['TenantId'] = $TenantId
               }
               if ($PSBoundParameters.ContainsKey('ClientTimeout')) {
                  $connectParams['ClientTimeout'] = $ClientTimeout
               }

               Write-Verbose "🦒 Connecting to Microsoft Graph with parameters:"
               Write-Verbose ($connectParams | ConvertTo-Json -Depth 5)
               try {
                  Connect-MgGraph @connectParams -ErrorVariable graphConnectError
               } finally {
                  # Connect-MgGraph errors are non-terminating unless $ErrorActionPreference is Stop.
                  # Check them for missing consent either way without changing how the error surfaces.
                  if ($graphConnectError) {
                     $null = Write-MtGraphConsentHelp -ErrorRecord $graphConnectError -GraphClientId $GraphClientId `
                        -TenantId $TenantId -Environment $Environment `
                        -SendMail:$SendMail -SendTeamsMessage:$SendTeamsMessage -Privileged:$Privileged -IncludePreview:$IncludePreview -Backup:$Backup -Restore:$Restore
                  }
               }

               $graphContext = Get-MgContext
               if ($graphConnectError -or -not $graphContext) {
                  $graphFailure = if ($graphConnectError) { Get-ErrorSummary $graphConnectError[0] } else { 'Not signed in' }
                  Add-ConnectionResult -Name 'Microsoft Graph' -Status 'Failed' -Details $graphFailure
               } else {
                  $graphAccount = if ($graphContext.Account) { $graphContext.Account } else { $graphContext.AppName }
                  Add-ConnectedService 'Graph'
                  Add-ConnectionResult -Name 'Microsoft Graph' -Status 'Connected' -Details $graphAccount
               }

               #ensure TenantId
               if (-not $TenantId) {
                  $TenantId = $graphContext.TenantId
               }

            } catch [Management.Automation.CommandNotFoundException] {
               Write-Verbose 'The Graph PowerShell module is not installed. For more information see https://learn.microsoft.com/powershell/microsoftgraph/installation'
               Add-ConnectionResult -Name 'Microsoft Graph' -Status 'Not installed' -Details 'Run: Install-Module Microsoft.Graph.Authentication -Scope CurrentUser'
            } catch {
               Write-Verbose "Failed to connect to Microsoft Graph: $($_.Exception.Message)"
               Add-ConnectionResult -Name 'Microsoft Graph' -Status 'Failed' -Details (Get-ErrorSummary $_)
            }
         }
      }

      'MaesterRest' {
         $restServices = @('ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline' | Where-Object { $Service -contains $_ -or $Service -contains 'All' })
         if ($restServices.Count -eq 0) { continue }
         # Forget the earlier REST connection of each service first, so a failed sign-in (or a missing
         # certificate) never leaves another tenant's token answering reads. Without -UseRest the service
         # connects through its module, which reads only while no REST token is kept.
         # Only the reads of a service whose token goes are dropped; other services keep their snapshot.
         foreach ($name in $restServices) {
            if (-not $__MtSession.ServiceTokens -or -not $__MtSession.ServiceTokens.ContainsKey($name)) { continue }
            $null = $__MtSession.ServiceTokens.Remove($name)
            if ($__MtSession.ServiceCache) {
               foreach ($key in @($__MtSession.ServiceCache.Keys | Where-Object { "$_".StartsWith("$name|") })) { $__MtSession.ServiceCache.Remove($key) }
            }
            switch ($name) {
               'SharePointOnline' { $__MtSession.SpoCache = @{} }
               'Teams' { $__MtSession.TeamsCache = @{} }
               default { $__MtSession.ExoCache = @{} }
            }
         }
         if (-not $UseRest) { continue }
         $restParams = @{ UseDeviceCode = $UseDeviceCode }
         if ($SharePointAdminUrl) { $restParams['SharePointAdminUrl'] = $SharePointAdminUrl }
         if ($SharePointClientId) { $restParams['SharePointClientId'] = $SharePointClientId }
         if ($TenantId) { $restParams['TenantId'] = $TenantId }
         if ($RestOrganization) { $restParams['Organization'] = $RestOrganization }
         if ($RestComplianceEndpointUri) { $restParams['ComplianceEndpointUri'] = $RestComplianceEndpointUri }
         $restCertificate = $RestCertificate
         if (-not $restCertificate -and $RestCertificateThumbprint) {
            $restCertificate = @('Cert:\CurrentUser\My', 'Cert:\LocalMachine\My' | ForEach-Object {
                  Get-Item -LiteralPath "$_\$RestCertificateThumbprint" -ErrorAction SilentlyContinue
               }) | Select-Object -First 1
            if (-not $restCertificate) {
               foreach ($name in $restServices) { Add-ConnectionResult -Name $name -Status 'Failed' -Details "No certificate with thumbprint $RestCertificateThumbprint in the CurrentUser or LocalMachine My store" }
               continue
            }
         }
         if ($restCertificate) {
            $restParams['Certificate'] = $restCertificate
            $restParams['ClientId'] = $RestClientId
         }
         # Teams follows -TeamsEnvironmentName when it is given, as the module path does; otherwise Exchange's cloud.
         $restTeamsEnvironment = if ($TeamsEnvironmentName) {
            @{ TeamsGCCH = 'O365USGovGCCHigh'; TeamsDOD = 'O365USGovDoD'; TeamsChina = 'O365China' }[$TeamsEnvironmentName]
         }
         if (-not $restTeamsEnvironment) { $restTeamsEnvironment = $ExchangeEnvironmentName }
         $restGroups = if ($restTeamsEnvironment -eq $ExchangeEnvironmentName) {
            , @{ Service = $restServices; Environment = $ExchangeEnvironmentName }
         } else {
            @(
               @{ Service = @($restServices | Where-Object { $_ -ne 'Teams' }); Environment = $ExchangeEnvironmentName }
               @{ Service = @($restServices | Where-Object { $_ -eq 'Teams' }); Environment = $restTeamsEnvironment }
            ) | Where-Object { $_.Service.Count -gt 0 }
         }
         foreach ($group in $restGroups) {
            try {
               foreach ($result in (Connect-MtServiceRest @restParams -Service $group.Service -Environment $group.Environment)) {
                  Add-ConnectionResult -Name $result.Name -Status $result.Status -Details $result.Details
               }
            } catch {
               foreach ($name in $group.Service) { Add-ConnectionResult -Name $name -Status 'Failed' -Details (Get-ErrorSummary $_) }
            }
         }
      }

      'MicrosoftTeams' {
         # With -UseRest, Teams is signed in to in the MaesterRest step instead.
         if ($UseRest) { continue }
         if ($Service -contains 'Teams' -or $Service -contains 'All') {
            $teamsEnvironment = if ($TeamsEnvironmentName) { $TeamsEnvironmentName } else {
               @{ O365USGovGCCHigh = 'TeamsGCCH'; O365USGovDoD = 'TeamsDOD'; O365China = 'TeamsChina' }[$ExchangeEnvironmentName]
            }
            $__MtSession.TeamsCache = @{}
            $__MtSession.TeamsUnifiedSettingsAccessToken = $null
            $__MtSession.TeamsUnifiedSettingsTenantId = $null
            $__MtSession.TeamsEnvironmentName = $teamsEnvironment
            Write-Verbose 'Connecting to Microsoft Teams'
            try {
               $teamsParams = @{ ErrorAction = 'Stop' }
               if ($UseDeviceCode) {
                  $teamsParams['UseDeviceAuthentication'] = $true
               }
               # Without -TeamsEnvironmentName, sign in to Teams in the same cloud as Exchange Online, so a GCC High
               # or DoD tenant does not sign in to the commercial cloud.
               if ($teamsEnvironment) {
                  $teamsParams['TeamsEnvironmentName'] = $teamsEnvironment
               }
               $teamsConnection = Connect-MicrosoftTeams @teamsParams
               $teamsAccount = if ($teamsConnection.Account.Id) { $teamsConnection.Account.Id } elseif ($teamsConnection.Account) { "$($teamsConnection.Account)" }
               Add-ConnectedService 'Teams'
               Add-ConnectionResult -Name 'Microsoft Teams' -Status 'Connected' -Details $teamsAccount

               try {
                  $graphContext = Get-MgContext -ErrorAction SilentlyContinue
                  $unifiedSettingsSupported = (
                     $graphContext -and
                     [string]$graphContext.AuthType -eq 'Delegated' -and
                     (-not $graphContext.Environment -or $graphContext.Environment -eq 'Global') -and
                     $teamsEnvironment -notin @('TeamsChina', 'TeamsGCCH', 'TeamsDOD')
                  )
                  if ($unifiedSettingsSupported) {
                     $tokenParams = @{ Context = $graphContext }
                     if ($UseDeviceCode) {
                        $tokenParams['UseDeviceCode'] = $true
                     }
                     $unifiedSettingsAccessToken = Get-MtTeamsUnifiedSettingsAccessToken @tokenParams
                     if ([string]::IsNullOrWhiteSpace([string]$unifiedSettingsAccessToken)) {
                        throw 'Microsoft identity platform returned no access token for Teams unified app settings.'
                     }
                     $__MtSession.TeamsUnifiedSettingsAccessToken = $unifiedSettingsAccessToken
                     $__MtSession.TeamsUnifiedSettingsTenantId = [string]$graphContext.TenantId
                  }
               } catch {
                  Write-Warning "Microsoft Teams connected, but unified app settings authentication failed. CISA Teams app checks will use legacy app permission policies. $($_.Exception.Message)"
               }
            } catch [Management.Automation.CommandNotFoundException] {
               Write-Verbose 'The Teams PowerShell module is not installed. For more information see https://learn.microsoft.com/microsoftteams/teams-powershell-install'
               Add-ConnectionResult -Name 'Microsoft Teams' -Status 'Not installed' -Details 'Run: Install-Module MicrosoftTeams -Scope CurrentUser'
            } catch {
               Write-Verbose "Failed to connect to Microsoft Teams: $($_.Exception.Message)"
               Add-ConnectionResult -Name 'Microsoft Teams' -Status 'Failed' -Details (Get-ErrorSummary $_)
            }
         }
      }

      'PnP.PowerShell' {
         # SharePoint Online via PnP — must run AFTER Graph to avoid Microsoft.Graph.Core DLL conflict.
         # With -UseRest, SharePoint Online is signed in to in the MaesterRest step instead.
         if ($UseRest) { continue }
         if ($Service -contains 'SharePointOnline' -or $Service -contains 'All') {
            Write-Verbose 'Connecting to SharePoint Online via PnP'

            $resolvedSharePointClientId = $SharePointClientId

            if (-not $resolvedSharePointClientId) {
               Write-Verbose 'SharePoint Online connection skipped because -SharePointClientId was not provided.'
               Add-ConnectionResult -Name 'SharePoint Online' -Status 'Skipped' -Details '-SharePointClientId was not provided'
            } elseif (-not $SharePointAdminUrl -and $Service -notcontains 'Graph' -and $Service -notcontains 'All') {
               Write-Verbose "SharePoint admin URL auto-discovery requires a Microsoft Graph connection. Either include 'Graph' in -Service or supply -SharePointAdminUrl explicitly (e.g. https://contoso-admin.sharepoint.com)."
               Add-ConnectionResult -Name 'SharePoint Online' -Status 'Skipped' -Details 'Include Graph in -Service or pass -SharePointAdminUrl'
            } elseif ($SharePointCertificateThumbprint -and -not $TenantId) {
               Add-ConnectionResult -Name 'SharePoint Online' -Status 'Failed' -Details '-TenantId is required with -SharePointCertificateThumbprint'
            } elseif (-not (Get-Module -ListAvailable -Name PnP.PowerShell)) {
               Write-Verbose 'The PnP.PowerShell module is not installed. For more information see https://pnp.github.io/powershell/articles/installation.html'
               Add-ConnectionResult -Name 'SharePoint Online' -Status 'Not installed' -Details 'Run: Install-Module PnP.PowerShell -Scope CurrentUser'
            } else {
               try {
                  # Use the provided admin URL or auto-discover from the tenant's initial domain
                  if ($SharePointAdminUrl) {
                     $spoAdminUrl = $SharePointAdminUrl
                     Write-Verbose "Using provided SharePoint admin URL: $spoAdminUrl"
                  } else {
                     $domains = Invoke-MtGraphRequest -RelativeUri "domains" -ApiVersion "v1.0"
                     $initialDomain = ($domains | Where-Object { $_.isInitial -eq $true }).id
                     $tenantPrefix = ($initialDomain -split '\.')[0]
                     $spoAdminUrl = "https://$tenantPrefix-admin.sharepoint.com"
                     Write-Verbose "Resolved SharePoint admin URL: $spoAdminUrl"
                  }

                  Import-Module PnP.PowerShell -ErrorAction Stop
                  $pnpParams = @{
                     Url      = $spoAdminUrl
                     ClientId = $resolvedSharePointClientId
                  }
                  if ($SharePointCertificateThumbprint) {
                     $pnpParams['Thumbprint'] = $SharePointCertificateThumbprint
                     $pnpParams['Tenant'] = $TenantId
                  } else {
                     if ($UseDeviceCode) {
                        $pnpParams['DeviceLogin'] = $true
                     } else {
                        $pnpParams['Interactive'] = $true
                     }
                     if ($TenantId) {
                        $pnpParams['Tenant'] = $TenantId
                     }
                  }
                  Connect-PnPOnline @pnpParams -ErrorAction Stop
                  # Settings read through an earlier PnP connection may be another tenant's.
                  $__MtSession.SpoCache = @{}
                  Add-ConnectedService 'SharePointOnline'
                  Add-ConnectionResult -Name 'SharePoint Online' -Status 'Connected' -Details $spoAdminUrl
               } catch {
                  Write-Verbose "Failed to connect to SharePoint Online: $($_.Exception.Message)"
                  Add-ConnectionResult -Name 'SharePoint Online' -Status 'Failed' -Details (Get-ErrorSummary $_)
               }
            }
         }
      }
   }

   if ($Service -contains 'GitHub') {
      Write-Verbose 'Connecting to GitHub'
      $connectGitHubParams = @{}
      if (-not [string]::IsNullOrWhiteSpace($GitHubOrganization)) {
         $connectGitHubParams['Organization'] = $GitHubOrganization
      }
      try {
         # Connect-MtGitHub explains its own failures, so the summary only needs the outcome.
         Connect-MtGitHub @connectGitHubParams
         $gitHubConnection = $__MtSession.GitHubConnection
         if ($gitHubConnection.Connected) {
            Add-ConnectedService 'GitHub'
            Add-ConnectionResult -Name 'GitHub' -Status 'Connected' -Details $gitHubConnection.Organization
         } else {
            $gitHubFailure = if ($gitHubConnection.FailureReason) { "$($gitHubConnection.FailureReason), see the message above" } else { 'See the message above' }
            Add-ConnectionResult -Name 'GitHub' -Status 'Failed' -Details $gitHubFailure
         }
      } catch {
         Write-Verbose "Failed to connect to GitHub: $($_.Exception.Message)"
         Add-ConnectionResult -Name 'GitHub' -Status 'Failed' -Details (Get-ErrorSummary $_)
      }
   }

   # Azure DevOps connects through the community ADOPS module, which Maester does not require. It runs after
   # Az.Accounts so a context from -Service Azure in the same call can supply the token.
   $azureDevOpsProblem = $null
   if ($Service -contains 'AzureDevOps') {
      Write-Verbose 'Connecting to Azure DevOps'
      # A failed reconnect must not leave a previous successful probe visible.
      $__MtSession.AzureDevOpsConnectionCache = 'NotConnected'
      try {
         $adoModule = Get-Module -Name ADOPS
         $adoAvailable = $adoModule -or (Get-Module -Name ADOPS -ListAvailable)
         if ($adoAvailable -and -not $adoModule) {
            Import-Module -Name ADOPS -Global -ErrorAction Stop
         }
         if ($adoAvailable -and [string]::IsNullOrWhiteSpace($AzureDevOpsOrganization)) { Read-ConnectionConfig }
         $organization = if (-not [string]::IsNullOrWhiteSpace($AzureDevOpsOrganization)) { $AzureDevOpsOrganization.Trim() } else { Get-MtSetting -Name 'AzureDevOpsOrganization' }
         if (-not $adoAvailable) {
            $azureDevOpsProblem = @{
               Message  = 'The ADOPS PowerShell module is not installed, so Maester cannot connect to Azure DevOps. Run: Install-Module ADOPS -Scope CurrentUser'
               Category = [System.Management.Automation.ErrorCategory]::NotInstalled
            }
            Add-ConnectionResult -Name 'Azure DevOps' -Status 'Not installed' -Details 'Run: Install-Module ADOPS -Scope CurrentUser'
         } elseif ([string]::IsNullOrWhiteSpace($organization)) {
            # Without an organization there is nothing to connect to, so an existing ADOPS session (for example
            # from Connect-ADOPS) is kept rather than torn down. Test-MtConnection verifies it the way it does
            # for every run, so the summary reports the organization the tests will actually read.
            $__MtSession.AzureDevOpsConnectionCache = $null
            $existingOrganization = if (Test-MtConnection -Service AzureDevOps) { $__MtSession.AzureDevOpsConnectionCache['Organization'] }
            if ($existingOrganization) {
               Write-Warning "No Azure DevOps organization specified. Using the existing ADOPS session to '$existingOrganization'. Provide -AzureDevOpsOrganization or set AzureDevOpsOrganization in maester-config.json to connect to a different organization."
               Add-ConnectedService 'AzureDevOps'
               Add-ConnectionResult -Name 'Azure DevOps' -Status 'Connected' -Details "$existingOrganization (existing ADOPS session; no organization specified)"
            } else {
               $azureDevOpsProblem = @{
                  Message  = 'No Azure DevOps organization specified. Provide -AzureDevOpsOrganization or set AzureDevOpsOrganization in maester-config.json.'
                  Category = [System.Management.Automation.ErrorCategory]::InvalidArgument
               }
               Add-ConnectionResult -Name 'Azure DevOps' -Status 'Skipped' -Details 'Provide -AzureDevOpsOrganization or set AzureDevOpsOrganization in maester-config.json'
            }
         } else {
            # ADOPS persists the organization. A failed token request or sign-in must not revive
            # the previous organization when Invoke-Maester resets its per-run connection probe.
            Disconnect-ADOPS -ErrorAction Stop
            $connectAdoParams = @{ Organization = $organization; ErrorAction = 'Stop' }
            if ($TenantId) {
               $connectAdoParams['TenantId'] = $TenantId
            }
            $azContext = if (Get-Command -Name Get-AzContext -ErrorAction SilentlyContinue) { Get-AzContext -ErrorAction SilentlyContinue }
            if ($azContext) {
               # ADOPS still verifies organization access when given an OAuth token.
               Write-Verbose "Getting an Azure DevOps access token from the Az context of '$($azContext.Account.Id)'"
               $tokenParams = @{ ResourceUrl = '499b84ac-1321-427f-aa17-267ca6975798'; ErrorAction = 'Stop' }
               $tokenTenant = if ($TenantId) { $TenantId } elseif ($azContext.Tenant.Id) { $azContext.Tenant.Id }
               if ($tokenTenant) {
                  $tokenParams['TenantId'] = $tokenTenant
               }
               $accessToken = (Get-AzAccessToken @tokenParams).Token
               if ($accessToken -is [securestring]) {
                  $accessToken = ConvertFrom-SecureString -SecureString $accessToken -AsPlainText
               }
               $connectAdoParams['OAuthToken'] = $accessToken
            } else {
               Write-Verbose 'No Az context found. Connect-ADOPS signs in interactively.'
            }

            $adoConnection = Connect-ADOPS @connectAdoParams
            # Test-MtConnection caches its Azure DevOps probe, so let it check the new connection.
            $__MtSession.AzureDevOpsConnectionCache = $null
            $adoIdentity = if ($adoConnection -is [System.Collections.IDictionary]) { $adoConnection['Identity'] }
            Add-ConnectedService 'AzureDevOps'
            Add-ConnectionResult -Name 'Azure DevOps' -Status 'Connected' -Details (@($organization, $adoIdentity | Where-Object { $_ }) -join ', ')
         }
      } catch {
         Write-Verbose "Failed to connect to Azure DevOps: $($_.Exception.Message)"
         Add-ConnectionResult -Name 'Azure DevOps' -Status 'Failed' -Details (Get-ErrorSummary $_)
      }
   }

    # Active Directory connection validation is separate from OrderedImport because it has no module conflicts.
    if ($Service -contains 'ActiveDirectory') {
       Write-Verbose 'Connecting to Active Directory through the protocol-aware LDAP path'
       Add-Type -AssemblyName System.DirectoryServices.Protocols
       try {
          $connectAdParameters = @{
             AuthMode = $ActiveDirectoryAuthMode
             TlsMode  = $ActiveDirectoryTlsMode
          }

          foreach ($selectorName in 'ActiveDirectoryForest', 'ActiveDirectoryDomain', 'ActiveDirectoryServer', 'ActiveDirectoryCredential') {
             if ($PSBoundParameters.ContainsKey($selectorName)) {
                $connectAdParameters[$selectorName] = $PSBoundParameters[$selectorName]
             }
          }

          if ($ActiveDirectoryForceUnencrypted.IsPresent) {
             $connectAdParameters['ForceUnencrypted'] = $true
          }
          if ($ActiveDirectoryForceUnsigned.IsPresent) {
             $connectAdParameters['ForceUnsigned'] = $true
          }
          if ($ActiveDirectoryAllowPlaintextPassword.IsPresent) {
             $connectAdParameters['AllowPlaintextPassword'] = $true
          }

          if ($ActiveDirectorySkipCertificateCheck.IsPresent) {
             $connectAdParameters['SkipCertificateCheck'] = $true
          }

          Connect-MtAdTarget @connectAdParameters
          Write-Verbose ("Active Directory protocol evidence: resolved target '{0}', domain '{1}', forest '{2}', auth '{3}', TLS '{4}'." -f `
                $__MtSession.ADConnection.ResolvedServer,
                $__MtSession.ADConnection.ResolvedDomain,
                $__MtSession.ADConnection.ResolvedForest,
                $__MtSession.ADConnection.AuthenticationMode,
                $__MtSession.ADConnection.TlsMode)
          $adDetails = "{0} ({1})" -f $__MtSession.ADConnection.ResolvedDomain, $__MtSession.ADConnection.ResolvedServer
          if ($__MtSession.ADConnection.TlsMode -eq 'None') {
             $adDetails += ' - TLS/sealing disabled (test lab only)'
             if ($__MtSession.ADConnection.ForceUnsigned -or $__MtSession.ADConnection.AuthenticationMode -eq 'Basic') {
                $adDetails += ', unsigned'
             }
             if ($__MtSession.ADConnection.AllowPlaintextPassword) {
                $adDetails += ', plaintext password'
             }
          }
          Add-ConnectedService 'ActiveDirectory'
          Add-ConnectionResult -Name 'Active Directory' -Status 'Connected' -Details $adDetails
       } catch {
          Write-Verbose "Failed to connect to Active Directory: $($_.Exception.Message)"
          Add-ConnectionResult -Name 'Active Directory' -Status 'Failed' -Details (Get-ErrorSummary $_)
       }
    }

    # Maester Pack connectors (Maester Packs design, section 6.2), after Maester's own services so a connector can use them.
    if ($packServices.Count -gt 0) {
       $packConfig = $null
       foreach ($packService in $packServices) {
          $entry = (Get-MtServiceRegistry).Services[$packService]
          $displayName = ConvertTo-MtPackSafeText $entry.DisplayName
          # Settings can fail to bind before the connector runs. Never fall back to the previous account.
          $__MtSession.PackConnections.Remove($packService)
          $connected = $false
          $failure = 'Could not load the pack settings. Check -ServiceSetting and the Maester config.'
          try {
             $packConfig ??= Resolve-MtRunConfig -Path (Get-Location).Path -WarningAction SilentlyContinue
             $explicit = if ($ServiceSetting.ContainsKey($packService)) { $ServiceSetting[$packService] } elseif ($packServices.Count -eq 1 -and -not ($ServiceSetting.Values | Where-Object { $_ -is [System.Collections.IDictionary] })) { $ServiceSetting } else { @{} }
             $settings = Get-MtPackConnectorSetting -Service $packService -RunConfig $packConfig -Explicit $explicit
             $failure = 'The pack connector could not connect. Check the connection settings and try again.'
             Write-Verbose "Connecting to $displayName through the pack $($entry.Pack.Id)"
             $null = Invoke-MtPackConnector -Service $packService -Function Connect -Setting $settings
             if (Test-MtPackConnection -Service $packService) {
                $state = $__MtSession.PackConnections[$packService]
                Add-ConnectedService $packService
                Add-ConnectionResult -Name $displayName -Status 'Connected' -Details $(if ($state) { @($state.Account, $state.Tenant | Where-Object { $_ }) -join ', ' } else { '' })
                $connected = $true
             } else {
                Add-ConnectionResult -Name $displayName -Status 'Failed' -Details $failure
             }
          } catch {
             # Binding and connector exceptions can contain credentials, even on their first line.
             Write-Verbose "Failed to connect to ${displayName}: $failure"
             Add-ConnectionResult -Name $displayName -Status 'Failed' -Details $failure
          } finally {
             # Connect or Renew may have saved state before the failure.
             if (-not $connected) { $__MtSession.PackConnections.Remove($packService) }
          }
       }
    }

   Write-MtConnectionSummary -Summary $connectionSummary
   $__MtSession.ConnectionSummary = $connectionSummary

   # A missing ADOPS module or organization stops nothing else: it warns when other services were requested
   # and is an error only when Azure DevOps was the one service asked for.
   if ($azureDevOpsProblem) {
      if (@($Service).Count -eq 1 -and $packServices.Count -eq 0) {
         Write-Error -Message $azureDevOpsProblem.Message -Category $azureDevOpsProblem.Category
      } else {
         Write-Warning $azureDevOpsProblem.Message
      }
   }
} # end function Connect-Maester
