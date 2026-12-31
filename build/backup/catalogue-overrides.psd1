# Facts for build/backup/New-MtBackupCatalogue.ps1 that the Microsoft365DSC data does not hold.
# Only API shapes are recorded here (URLs, cmdlet names, permissions), never code from another project.
@{
    # The service folder of a Microsoft365DSC resource, by name prefix; the first match wins.
    ServicePrefixes           = @(
        @{ Prefix = 'AADNetworkAccess'; Service = 'global-secure-access' }
        @{ Prefix = 'AADFilteringPolicy'; Service = 'global-secure-access' }
        @{ Prefix = 'AADFilteringProfile'; Service = 'global-secure-access' }
        @{ Prefix = 'AADRemoteNetwork'; Service = 'global-secure-access' }
        @{ Prefix = 'AAD'; Service = 'entra' }
        @{ Prefix = 'ADO'; Service = 'azure-devops' }
        @{ Prefix = 'AzureDiagnosticSettings'; Service = 'entra' }
        @{ Prefix = 'AzureVerifiedIdFaceCheck'; Service = 'entra' }
        @{ Prefix = 'Azure'; Service = 'azure' }
        @{ Prefix = 'IntuneDiagnosticSettings'; Service = 'intune' }
        @{ Prefix = 'Intune'; Service = 'intune' }
        @{ Prefix = 'EXO'; Service = 'exchange' }
        @{ Prefix = 'SPO'; Service = 'sharepoint' }
        @{ Prefix = 'OD'; Service = 'sharepoint' }
        @{ Prefix = 'SC'; Service = 'purview' }
        @{ Prefix = 'SH'; Service = 'graph' }
        @{ Prefix = 'Teams'; Service = 'teams' }
        @{ Prefix = 'PP'; Service = 'power-platform' }
        @{ Prefix = 'O365AdminAuditLogConfig'; Service = 'exchange' }
        @{ Prefix = 'O365AgentSettings'; Service = 'copilot' }
        @{ Prefix = 'O365CopilotSettings'; Service = 'copilot' }
        @{ Prefix = 'O365ExternalConnection'; Service = 'copilot' }
        @{ Prefix = 'O365OrgCustomizationSetting'; Service = 'exchange' }
        @{ Prefix = 'O365'; Service = 'graph' }
        @{ Prefix = 'Places'; Service = 'exchange' }
        @{ Prefix = 'Sentinel'; Service = 'defender' }
        @{ Prefix = 'Defender'; Service = 'defender' }
        @{ Prefix = 'Fabric'; Service = 'fabric' }
        @{ Prefix = 'Commerce'; Service = 'graph' }
        @{ Prefix = 'Viva'; Service = 'graph' }
    )

    # Prefixes left out of a type name made from a resource name (AADConditionalAccessPolicy -> conditional-access-policy).
    StemPrefixes              = @('AAD', 'Intune', 'EXO', 'SPO', 'OD', 'SC', 'SH', 'Teams', 'PP', 'ADO', 'Azure', 'Defender', 'Fabric', 'O365', 'Sentinel', 'Commerce', 'Viva')

    # Spellings rewritten before a resource name is split into words (case-sensitive).
    KebabWords                = @(
        @{ From = 'iOS'; To = 'Ios' }
        @{ From = 'IOS'; To = 'Ios' }
        @{ From = 'iOs'; To = 'Ios' }
        @{ From = 'macOS'; To = 'Macos' }
        @{ From = 'MacOS'; To = 'Macos' }
        @{ From = 'AzureAD'; To = 'AzureAd' }
        @{ From = 'B2B'; To = 'B2b' }
        @{ From = 'B2C'; To = 'B2c' }
        @{ From = 'B2X'; To = 'B2x' }
        @{ From = 'HoloLens'; To = 'Hololens' }
        @{ From = 'OneDrive'; To = 'Onedrive' }
        @{ From = 'SharePoint'; To = 'Sharepoint' }
        @{ From = 'WiFi'; To = 'Wifi' }
        @{ From = 'eDiscovery'; To = 'Ediscovery' }
    )

    # How a word of a type name is written in its display name.
    DisplayWords              = @{
        aad = 'Entra'; ad = 'AD'; api = 'API'; apns = 'APNs'; asr = 'ASR'; atp = 'ATP'; azure = 'Azure'; b2b = 'B2B'; b2c = 'B2C'
        b2x = 'B2X'; cdn = 'CDN'; configmgr = 'ConfigMgr'; copilot = 'Copilot'; cs = 'CS'; dane = 'DANE'; defender = 'Defender'
        dkim = 'DKIM'; dlp = 'DLP'; dmarc = 'DMARC'; dns = 'DNS'; edr = 'EDR'; entra = 'Entra'; eop = 'EOP'; epm = 'EPM'
        exchange = 'Exchange'; fabric = 'Fabric'; fido2 = 'FIDO2'; google = 'Google'; hololens = 'HoloLens'; hyper = 'Hyper'
        id = 'ID'; intune = 'Intune'; ios = 'iOS'; ip = 'IP'; irm = 'IRM'; lan = 'LAN'; linux = 'Linux'; macos = 'macOS'
        mam = 'MAM'; mdm = 'MDM'; mfa = 'MFA'; microsoft = 'Microsoft'; microsoft365 = 'Microsoft 365'; mtd = 'MTD'
        ndes = 'NDES'; oauth = 'OAuth'; od = 'OneDrive'; office365 = 'Office 365'; ome = 'OME'; onedrive = 'OneDrive'
        outlook = 'Outlook'; owa = 'OWA'; pde = 'PDE'; pfx = 'PFX'; pim = 'PIM'; pkcs = 'PKCS'; pnp = 'PnP'; pstn = 'PSTN'
        qr = 'QR'; saml = 'SAML'; scep = 'SCEP'; sharepoint = 'SharePoint'; smtp = 'SMTP'; sms = 'SMS'; spo = 'SharePoint'
        teams = 'Teams'; ui = 'UI'; url = 'URL'; urls = 'URLs'; uri = 'URI'; viva = 'Viva'; vpn = 'VPN'; wifi = 'Wi-Fi'
        win32 = 'Win32'; windows = 'Windows'; windows10 = 'Windows 10'; windows365 = 'Windows 365'; x509 = 'X.509'; xml = 'XML'
        android = 'Android'; apple = 'Apple'; autopilot = 'Autopilot'; bitlocker = 'BitLocker'; dep = 'DEP'; esp = 'ESP'
        hr = 'HR'; sso = 'SSO'; tls = 'TLS'; ux = 'UX'; v = 'V'; ediscovery = 'eDiscovery'; m365 = 'Microsoft 365'
    }

    # Phrases written as proper names in a display name.
    DisplayPhrases            = @{
        'conditional access'      = 'Conditional Access'
        'global secure access'    = 'Global Secure Access'
        'safe links'              = 'Safe Links'
        'safe attachments'        = 'Safe Attachments'
        'verified id'             = 'Verified ID'
        'power platform'          = 'Power Platform'
        'power apps'              = 'Power Apps'
        'devops'                  = 'DevOps'
    }

    # Permissions Microsoft365DSC asks for only to turn ids into names; left out when another permission remains.
    ResolutionOnlyPermissions = @('Group.Read.All', 'GroupMember.Read.All', 'User.Read.All', 'User.ReadBasic.All')

    # Properties left out of contentHash for every entry of a kind.
    Volatile                  = @{
        graph  = @('createdDateTime', 'lastModifiedDateTime', 'modifiedDateTime')
        cmdlet = @('WhenChanged', 'WhenChangedUTC', 'WhenCreated', 'WhenCreatedUTC')
        rest   = @()
    }

    # The cmdlet entries Backup-MtTenant reads, over REST with the token Set-MtServiceToken keeps (no module). Each was
    # read on a test tenant with a Global Reader app: Exchange Online and Security & Compliance with the admin API
    # (InvokeCommand), Teams with the configuration API, whose output was compared with the MicrosoftTeams module's.
    # Left out: cmdlets that need a parameter to list anything (Get-MailboxFolderPermission, Get-RoleGroupMember,
    # Get-TenantAllowBlockListItems, Get-DnssecStatusForVerifiedDomain, Get-InsiderRiskEntityList); one object per
    # mailbox or user, which grows with the tenant (Get-MailboxAuditBypassAssociation, Get-AuthenticationPolicy
    # assignments, Get-MeetingInsightsSettings, Get-Place, Get-MigrationBatch); built-in data that another type holds
    # (Get-DataClassification, the SIT rule packages, which take a minute); cmdlets a reader role cannot run (403:
    # Get-AvailabilityConfig, Get-EmailAddressPolicy, Get-GlobalAddressList, Get-ResourceConfig, the eDiscovery cases,
    # searches and holds, insider risk, audit retention and security filters); and the Teams types the configuration
    # API does not serve (auto attendants, call queues, application instances, schedules, banner text, group policy
    # assignments, PSTN usages, phone number and custom app settings).
    EnabledCmdletTypes        = @(
        # Exchange Online
        'exchange/accepted-domain', 'exchange/active-sync-device-access-rule'
        'exchange/active-sync-organization-settings', 'exchange/address-book-policy', 'exchange/admin-audit-log-config'
        'exchange/anti-phish-policy', 'exchange/anti-phish-rule', 'exchange/application-access-policy'
        'exchange/arc-config', 'exchange/atp-built-in-protection-rule', 'exchange/atp-policy-for-o365'
        'exchange/atp-protection-policy-rule', 'exchange/authentication-policy', 'exchange/cas-mailbox-plan'
        'exchange/data-at-rest-encryption-policy', 'exchange/data-encryption-policy', 'exchange/dkim-signing-config'
        'exchange/email-tenant-settings', 'exchange/eop-protection-policy-rule', 'exchange/external-in-outlook'
        'exchange/hosted-connection-filter-policy', 'exchange/hosted-content-filter-policy'
        'exchange/hosted-content-filter-rule', 'exchange/hosted-outbound-spam-filter-policy'
        'exchange/hosted-outbound-spam-filter-rule', 'exchange/inbound-connector'
        'exchange/intra-organization-connector', 'exchange/irm-configuration', 'exchange/journal-rule'
        'exchange/mailbox-plan', 'exchange/malware-filter-policy', 'exchange/malware-filter-rule'
        'exchange/management-scope', 'exchange/message-classification', 'exchange/migration-endpoint'
        'exchange/mobile-device-mailbox-policy', 'exchange/ome-configuration', 'exchange/on-premises-organization'
        'exchange/organization-config', 'exchange/organization-relationship', 'exchange/outbound-connector'
        'exchange/owa-mailbox-policy', 'exchange/perimeter-configuration', 'exchange/phish-sim-override-rule'
        'exchange/policy-tip-config', 'exchange/quarantine-policy', 'exchange/remote-domain'
        'exchange/report-submission-policy', 'exchange/report-submission-rule', 'exchange/retention-policy'
        'exchange/retention-policy-tag', 'exchange/role-assignment-policy', 'exchange/role-group'
        'exchange/safe-attachment-policy', 'exchange/safe-attachment-rule', 'exchange/safe-links-policy'
        'exchange/safe-links-rule', 'exchange/sec-ops-override-rule', 'exchange/sharing-policy', 'exchange/smime-config'
        'exchange/teams-protection-policy', 'exchange/teams-protection-policy-rule'
        'exchange/tenant-allow-block-list-spoof-items', 'exchange/transport-config', 'exchange/transport-rule'
        # Security & Compliance (Purview)
        'purview/adaptive-scope', 'purview/app-retention-compliance-policy', 'purview/app-retention-compliance-rule'
        'purview/auto-sensitivity-label-policy', 'purview/auto-sensitivity-label-rule', 'purview/compliance-tag'
        'purview/device-conditional-access-policy', 'purview/device-conditional-access-rule'
        'purview/device-configuration-policy', 'purview/device-configuration-rule', 'purview/dlp-compliance-policy'
        'purview/dlp-compliance-rule', 'purview/dlp-keyword-dictionary', 'purview/dlp-sensitive-information-type'
        'purview/file-plan-property-authority', 'purview/file-plan-property-category'
        'purview/file-plan-property-citation', 'purview/file-plan-property-department'
        'purview/file-plan-property-reference-id', 'purview/file-plan-property-sub-category', 'purview/label-policy'
        'purview/protection-alert', 'purview/retention-compliance-policy', 'purview/retention-compliance-rule'
        'purview/retention-event-type', 'purview/role-group', 'purview/sensitivity-label'
        # SharePoint (the SharePoint admin REST API)
        'sharepoint/site-design', 'sharepoint/tenant', 'sharepoint/theme'
        # Teams
        'teams/acs-federation-configuration', 'teams/ai-policy', 'teams/app-permission-policy', 'teams/app-setup-policy'
        'teams/application-access-policy', 'teams/application-meeting-configuration', 'teams/audio-conferencing-policy'
        'teams/call-hold-policy', 'teams/call-park-policy', 'teams/calling-policy', 'teams/channels-policy'
        'teams/client-configuration', 'teams/compliance-recording-policy', 'teams/cortana-policy'
        'teams/dial-in-conferencing-tenant-settings', 'teams/education-assignments-app-policy'
        'teams/education-configuration', 'teams/emergency-call-routing-policy', 'teams/emergency-calling-policy'
        'teams/enhanced-encryption-policy', 'teams/events-policy', 'teams/external-access-configuration'
        'teams/federation-configuration', 'teams/feedback-policy', 'teams/files-policy'
        'teams/guest-calling-configuration', 'teams/guest-meeting-configuration', 'teams/guest-messaging-configuration'
        'teams/inbound-blocked-number-pattern', 'teams/inbound-exempt-number-pattern', 'teams/ip-phone-policy'
        'teams/media-connectivity-policy', 'teams/meeting-broadcast-configuration', 'teams/meeting-broadcast-policy'
        'teams/meeting-configuration', 'teams/meeting-policy', 'teams/messaging-configuration', 'teams/messaging-policy'
        'teams/mobility-policy', 'teams/multi-tenant-organization-configuration', 'teams/network-roaming-policy'
        'teams/notification-and-feeds-policy', 'teams/online-audio-conferencing-routing-policy'
        'teams/online-pstn-gateway', 'teams/online-voicemail-policy', 'teams/room-video-tele-conferencing-policy'
        'teams/shifts-policy', 'teams/sip-devices-configuration', 'teams/targeting-policy', 'teams/templates-policy'
        'teams/tenant-blocked-calling-numbers', 'teams/tenant-dial-plan', 'teams/tenant-network-region'
        'teams/tenant-network-site', 'teams/tenant-network-subnet', 'teams/tenant-trusted-ip-address'
        'teams/translation-rule', 'teams/unassigned-number-treatment', 'teams/update-management-policy'
        'teams/upgrade-configuration', 'teams/upgrade-policy', 'teams/vdi-policy', 'teams/video-interop-service-provider'
        'teams/virtual-appointments-policy', 'teams/voice-applications-policy', 'teams/voice-route'
        'teams/voice-routing-policy', 'teams/work-location-detection-policy', 'teams/workload-policy'
    )

    # Configuration resources with nothing to back up.
    SkipResources             = @{
        M365DSCRuleEvaluation = 'evaluates rules over other resources; reads no configuration of its own'
    }

    # Sources for resources the Microsoft365DSC data does not map to one list endpoint. Each value is one source or a
    # list of them. Kind graph: Path, ApiVersion; cmdlet: Endpoint, Command; rest: Endpoint, Path, Query. Name gives the
    # type name; MergeInto adds the source to another type (its group key) instead, with its Children.
    Resources                 = @{
        # Entra: endpoints that need a parent id are children of the parent's list.
        # Only the apps that have a federated credential, with the credentials expanded: one paged read instead of a
        # read of every app registration and one more per app (Graph: federatedIdentityCredentials supports $expand and
        # $filter /$count ne 0, an advanced query that needs ConsistencyLevel: eventual and $count=true).
        AADApplicationFederatedIdentityCredential        = @{ Kind = 'graph'; Path = '/applications'; ApiVersion = 'v1.0'; Name = 'application-federated-identity-credential'; Select = @('id', 'appId', 'displayName'); Filter = 'federatedIdentityCredentials/$count ne 0' }
        AADConnectorGroupApplicationProxy                = @{ Kind = 'graph'; Path = '/onPremisesPublishingProfiles/applicationProxy/connectorGroups' }
        AADCrossTenantIdentitySyncPolicyPartner          = @{ Kind = 'graph'; Path = '/policies/crossTenantAccessPolicy/partners'; MergeInto = 'graph:policies/crosstenantaccesspolicy/partners'; Children = @(@{ Property = 'identitySynchronization'; Path = '/policies/crossTenantAccessPolicy/partners/{id}/identitySynchronization'; Single = $true; IgnoreErrors = @('Request_ResourceNotFound', 'Directory_ObjectNotFound') }) }
        AADDomainFederation                              = @{ Kind = 'graph'; Path = '/domains'; MergeInto = 'graph:domains'; Children = @(@{ Property = 'federationConfiguration'; Path = '/domains/{id}/federationConfiguration'; IgnoreErrors = @('Request_ResourceNotFound') }) }
        AADEntitlementManagementAccessPackageCatalogResource = @{ Kind = 'graph'; Path = '/identityGovernance/entitlementManagement/accessPackageCatalogs'; MergeInto = 'graph:identitygovernance/entitlementmanagement/accesspackagecatalogs'; Children = @(@{ Property = 'accessPackageResources'; Path = '/identityGovernance/entitlementManagement/accessPackageCatalogs/{id}/accessPackageResources' }) }
        AADFederationConfiguration                       = @{ Kind = 'graph'; Path = '/directory/federationConfigurations/microsoft.graph.samlOrWsFedExternalDomainFederation'; Name = 'external-domain-federation'; Children = @(@{ Property = 'domains'; Path = '/directory/federationConfigurations/{id}/microsoft.graph.samlOrWsFedExternalDomainFederation/domains' }) }
        AADFilteringPolicyRule                           = @{ Kind = 'graph'; Path = '/networkAccess/filteringPolicies'; MergeInto = 'graph:networkaccess/filteringpolicies'; Children = @(@{ Property = 'policyRules'; Path = '/networkAccess/filteringPolicies/{id}/policyRules' }) }
        AADGroupEligibilityScheduleSettings              = @{ Kind = 'graph'; Path = '/policies/roleManagementPolicies'; Name = 'group-pim-policy' }
        AADIdentityProtectionPolicySettings              = @{ Kind = 'graph'; Path = '/identityProtection/policy'; Singleton = $true }
        AADOnPremisesPublishingProfilesSettings          = @{ Kind = 'graph'; Path = '/onPremisesPublishingProfiles/applicationProxy'; Singleton = $true; Name = 'application-proxy-settings' }
        AADOrganizationalBranding                        = @{ Kind = 'graph'; Path = '/organization'; MergeInto = 'graph:organization'; Children = @(
                @{ Property = 'branding'; Path = '/organization/{id}/branding'; Single = $true; IgnoreErrors = @('Request_ResourceNotFound') }
                @{ Property = 'brandingLocalizations'; Path = '/organization/{id}/branding/localizations' }
            ) }
        AADOrganizationCertificateBasedAuthConfiguration = @{ Kind = 'graph'; Path = '/organization'; MergeInto = 'graph:organization'; Children = @(@{ Property = 'certificateBasedAuthConfiguration'; Path = '/organization/{id}/certificateBasedAuthConfiguration' }) }
        AADRoleAssignmentScheduleRequest                 = @{ Kind = 'graph'; Path = '/roleManagement/directory/roleAssignmentSchedules'; Name = 'role-assignment-schedule' }
        AADRoleEligibilityScheduleRequest                = @{ Kind = 'graph'; Path = '/roleManagement/directory/roleEligibilitySchedules'; Name = 'role-eligibility-schedule' }
        AADVerifiedIdAuthority                           = @{ Kind = 'rest'; Endpoint = 'verifiedId'; Path = '/v1.0/verifiableCredentials/authorities'; Name = 'verified-id-authority'; Children = @(@{ Property = 'contracts'; Path = '/v1.0/verifiableCredentials/authorities/{id}/contracts' }) }
        AADVerifiedIdAuthorityContract                   = @{ Kind = 'rest'; Endpoint = 'verifiedId'; Path = '/v1.0/verifiableCredentials/authorities'; MergeInto = 'rest:verifiedId:v1.0/verifiablecredentials/authorities' }

        # Azure DevOps REST APIs, per organization.
        ADOOrganizationOwner                             = @{ Kind = 'rest'; Endpoint = 'azureDevOpsVssps'; Path = '/{organization}/_apis/Organization/Collections/Me'; Query = @{ 'api-version' = '7.1-preview.1' }; Name = 'organization-owner'; Singleton = $true }
        ADOPermissionGroup                               = @{ Kind = 'rest'; Endpoint = 'azureDevOpsVssps'; Path = '/{organization}/_apis/graph/groups'; Query = @{ 'api-version' = '7.1-preview.1' }; Name = 'permission-group'; Key = 'descriptor'; NameProperty = 'principalName'; Children = @(@{ Property = 'members'; Path = '/{organization}/_apis/GroupEntitlements/{id}/members'; Ids = $true; Query = @{ 'api-version' = '7.1' } }) }
        ADOPermissionGroupSettings                       = @{ Kind = 'rest'; Endpoint = 'azureDevOps'; Path = '/{organization}/_apis/securitynamespaces'; Query = @{ 'api-version' = '7.1-preview.1' }; Name = 'security-namespace'; Key = 'namespaceId'; Children = @(@{ Property = 'accessControlLists'; Path = '/{organization}/_apis/accesscontrollists/{id}'; Query = @{ 'api-version' = '7.2-preview.1' } }) }

        # Azure Resource Manager.
        AzureBillingAccountPolicy                        = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/providers/Microsoft.Billing/billingAccounts'; Query = @{ 'api-version' = '2024-04-01' }; Name = 'billing-account'; Children = @(@{ Property = 'policy'; Path = '{id}/policies/default'; Single = $true; Query = @{ 'api-version' = '2024-04-01' } }) }
        AzureBillingAccountsAssociatedTenant             = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/providers/Microsoft.Billing/billingAccounts'; MergeInto = 'rest:azureResourceManager:providers/microsoft.billing/billingaccounts'; Children = @(@{ Property = 'associatedTenants'; Path = '{id}/associatedTenants'; Query = @{ 'api-version' = '2024-04-01' } }) }
        AzureBillingAccountScheduledAction               = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/providers/Microsoft.Billing/billingAccounts'; MergeInto = 'rest:azureResourceManager:providers/microsoft.billing/billingaccounts'; Children = @(@{ Property = 'scheduledActions'; Path = '{id}/providers/Microsoft.CostManagement/scheduledActions'; Query = @{ 'api-version' = '2023-11-01' } }) }
        AzureBillingAccountsRoleAssignment               = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/providers/Microsoft.Billing/billingAccounts'; MergeInto = 'rest:azureResourceManager:providers/microsoft.billing/billingaccounts'; Children = @(@{ Property = 'billingRoleAssignments'; Path = '{id}/billingRoleAssignments'; Query = @{ 'api-version' = '2024-04-01' } }) }
        AzureDiagnosticSettings                          = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/providers/microsoft.aadiam/diagnosticSettings'; Query = @{ 'api-version' = '2017-04-01-preview' }; Name = 'diagnostic-setting' }
        AzureDiagnosticSettingsCustomSecurityAttribute   = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/providers/microsoft.AadCustomSecurityAttributesDiagnosticSettings/diagnosticSettings'; Query = @{ 'api-version' = '2017-04-01-preview' }; Name = 'custom-security-attribute-diagnostic-setting' }
        AzureRoleAssignmentScheduleRequest               = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/roleAssignmentSchedules'; Query = @{ 'api-version' = '2020-10-01' }; Name = 'role-assignment-schedule' }
        AzureRoleEligibilityScheduleRequest              = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/roleEligibilitySchedules'; Query = @{ 'api-version' = '2020-10-01' }; Name = 'role-eligibility-schedule' }
        AzureRoleEligibilityScheduleSettings             = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/roleManagementPolicies'; Query = @{ 'api-version' = '2020-10-01' }; Name = 'role-management-policy' }
        AzureVerifiedIdFaceCheck                         = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/subscriptions/{subscriptionId}/resourceGroups/{resourceGroupName}/providers/Microsoft.VerifiedId/authorities'; Query = @{ 'api-version' = '2024-01-26-preview' }; Name = 'verified-id-face-check' }
        IntuneDiagnosticSettings                         = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/providers/microsoft.intune/diagnosticSettings'; Query = @{ 'api-version' = '2017-04-01-preview' }; Name = 'diagnostic-setting' }
        SentinelAlertRule                                = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/subscriptions/{subscriptionId}/resourceGroups/{resourceGroupName}/providers/Microsoft.OperationalInsights/workspaces/{workspaceName}/providers/Microsoft.SecurityInsights/alertRules'; Query = @{ 'api-version' = '2024-04-01-preview' }; Name = 'sentinel-alert-rule' }
        SentinelThreatIntelligenceIndicator              = @{ Kind = 'rest'; Endpoint = 'azureResourceManager'; Path = '/subscriptions/{subscriptionId}/resourceGroups/{resourceGroupName}/providers/Microsoft.OperationalInsights/workspaces/{workspaceName}/providers/Microsoft.SecurityInsights/threatIntelligence/main/indicators'; Query = @{ 'api-version' = '2024-03-01' }; Name = 'sentinel-threat-intelligence-indicator' }

        # Other REST APIs.
        CommerceSelfServicePurchase                      = @{ Kind = 'rest'; Endpoint = 'licensing'; Path = '/v1/policies/AllowSelfServicePurchase/products'; Name = 'self-service-purchase'; Key = 'productId'; NameProperty = 'productName' }
        DefenderDeviceAuthenticatedScanDefinition        = @{ Kind = 'rest'; Endpoint = 'defenderEndpoint'; Path = '/api/DeviceAuthenticatedScanDefinitions'; Name = 'device-authenticated-scan-definition'; Redact = @('Password', 'ClientSecret', 'AuthPassphrase') }
        FabricAdminTenantSettings                        = @{ Kind = 'rest'; Endpoint = 'fabric'; Path = '/v1/admin/tenantsettings'; Name = 'tenant-settings'; Singleton = $false; Key = 'settingName'; NameProperty = 'title' }
        PPAdminDLPPolicy                                 = @{ Kind = 'rest'; Endpoint = 'powerPlatform'; Path = '/providers/Microsoft.BusinessAppPlatform/scopes/admin/apiPolicies'; Query = @{ 'api-version' = '2016-11-01' }; Name = 'dlp-policy'; Key = 'name'; NameProperty = 'properties.displayName' }
        PPDLPPolicyConnectorConfigurations               = @{ Kind = 'rest'; Endpoint = 'powerPlatform'; Path = '/providers/Microsoft.BusinessAppPlatform/scopes/admin/apiPolicies'; MergeInto = 'rest:powerPlatform:providers/microsoft.businessappplatform/scopes/admin/apipolicies'; Children = @(@{ Property = 'connectorConfigurations'; Path = '/providers/PowerPlatform.Governance/v1/tenants/{tenantId}/policies/{id}/policyconnectorconfigurations' }) }
        PPPowerAppPolicyUrlPatterns                      = @{ Kind = 'rest'; Endpoint = 'powerPlatform'; Path = '/providers/Microsoft.BusinessAppPlatform/scopes/admin/apiPolicies'; MergeInto = 'rest:powerPlatform:providers/microsoft.businessappplatform/scopes/admin/apipolicies'; Children = @(@{ Property = 'urlPatterns'; Path = '/providers/PowerPlatform.Governance/v1/tenants/{tenantId}/policies/{id}/urlPatterns' }) }
        PPTenantIsolationSettings                        = @{ Kind = 'rest'; Endpoint = 'powerPlatform'; Path = '/providers/PowerPlatform.Governance/v1/tenants/{tenantId}/tenantIsolationPolicy'; Query = @{ 'api-version' = '2016-11-01' }; Name = 'tenant-isolation-policy'; Singleton = $true }
        SHSpaceGroup                                     = @{ Kind = 'rest'; Endpoint = 'servicesHub'; Path = '/spaces'; Name = 'services-hub-space'; Key = 'spaceId'; Children = @(@{ Property = 'groups'; Path = '/spaces/{id}/groups' }) }
        SHSpaceUser                                      = @{ Kind = 'rest'; Endpoint = 'servicesHub'; Path = '/spaces'; MergeInto = 'rest:servicesHub:spaces'; Children = @(@{ Property = 'users'; Path = '/spaces/{id}/users' }) }
        SPORetentionLabelsSettings                       = @(
            @{ Kind = 'rest'; Endpoint = 'sharepointAdmin'; Path = '/_api/SP.CompliancePolicy.SPPolicyStoreProxy.GetAllowFilesWithKeepLabelToBeDeletedODB'; Name = 'retention-label-deletion-onedrive'; Singleton = $true }
            @{ Kind = 'rest'; Endpoint = 'sharepointAdmin'; Path = '/_api/SP.CompliancePolicy.SPPolicyStoreProxy.GetAllowFilesWithKeepLabelToBeDeletedSPO'; Name = 'retention-label-deletion-sharepoint'; Singleton = $true }
            @{ Kind = 'rest'; Endpoint = 'sharepointAdmin'; Path = '/_api/SP.CompliancePolicy.SPPolicyStoreProxy.GetAdvancedRecordVersioningDisabled'; Name = 'retention-record-versioning'; Singleton = $true }
            @{ Kind = 'rest'; Endpoint = 'sharepointAdmin'; Path = '/_api/SP.CompliancePolicy.SPPolicyStoreProxy.GetMetadataEditBlockingEnabled'; Name = 'retention-metadata-edit-blocking'; Singleton = $true }
        )

        # Graph endpoints the resources read with Invoke-MgGraphRequest.
        DefenderCustomDetectionRule                      = @{ Kind = 'graph'; Path = '/security/rules/detectionRules' }
        IntuneDeviceComplianceScriptLinux                = @{ Kind = 'graph'; Path = '/deviceManagement/reusablePolicySettings' }
        IntuneDeviceControlPolicySetting                 = @{ Kind = 'graph'; Path = '/deviceManagement/reusablePolicySettings' }
        IntuneEpmCertificatePolicySetting                = @{ Kind = 'graph'; Path = '/deviceManagement/reusablePolicySettings' }
        IntuneFirewallPolicySetting                      = @{ Kind = 'graph'; Path = '/deviceManagement/reusablePolicySettings' }
        IntuneDeviceComplianceScriptWindows10            = @{ Kind = 'graph'; Path = '/deviceManagement/deviceComplianceScripts'; Name = 'device-compliance-script' }
        IntuneDeviceManagementComplianceSettings         = @{ Kind = 'graph'; Path = '/deviceManagement/settings' }
        IntuneDeviceManagementDeviceDiagnosticSettings   = @{ Kind = 'graph'; Path = '/deviceManagement/settings' }
        IntuneWindowsDataProcessingSettings              = @{ Kind = 'graph'; Path = '/deviceManagement/dataProcessorServiceForWindowsFeaturesOnboarding'; Singleton = $true }
        IntuneWindowsUpdateForBusinessDriverUpdateProfileWindows10 = @{ Kind = 'graph'; Path = '/deviceManagement/windowsDriverUpdateProfiles' }
        IntuneWindowsUpdateForBusinessHotpatchProfileWindows10 = @{ Kind = 'graph'; Path = '/deviceManagement/windowsQualityUpdatePolicies' }
        O365AgentSettings                                = @{ Kind = 'graph'; Path = '/copilot/admin/policySettings' }
        O365CopilotSettings                              = @{ Kind = 'graph'; Path = '/copilot/admin/policySettings' }
        O365CopilotSettingsPeopleEnhancedPersonalization = @{ Kind = 'graph'; Path = '/copilot/settings/people/enhancedPersonalization'; Singleton = $true; Name = 'people-enhanced-personalization' }
        O365OrgCustomizationSetting                      = @{ Kind = 'cmdlet'; Endpoint = 'exchange'; Command = 'Get-OrganizationConfig' }
        O365OrgSettings                                  = @(
            @{ Kind = 'graph'; Path = '/admin/appsAndServices/settings'; Name = 'apps-and-services-settings'; Singleton = $true; Permissions = @('OrgSettings-AppsAndServices.Read.All') }
            @{ Kind = 'graph'; Path = '/admin/dynamics/customerVoice'; Name = 'customer-voice-settings'; Singleton = $true; Permissions = @('OrgSettings-DynamicsVoice.Read.All') }
            @{ Kind = 'graph'; Path = '/admin/forms/settings'; Name = 'forms-settings'; Singleton = $true; Permissions = @('OrgSettings-Forms.Read.All') }
            @{ Kind = 'graph'; Path = '/admin/microsoft365Apps/installationOptions'; Name = 'microsoft365-apps-installation-options'; Singleton = $true; Permissions = @('OrgSettings-Microsoft365Install.Read.All') }
            @{ Kind = 'graph'; Path = '/admin/todo/settings'; Name = 'todo-settings'; Singleton = $true; Permissions = @('OrgSettings-Todo.Read.All') }
            @{ Kind = 'graph'; Path = '/admin/reportSettings'; Name = 'report-settings'; Singleton = $true; Permissions = @('ReportSettings.Read.All') }
            @{ Kind = 'cmdlet'; Endpoint = 'exchange'; Command = 'Get-DefaultTenantMyAnalyticsFeatureConfig'; Name = 'my-analytics-feature-config'; Singleton = $true; Service = 'exchange'; Permissions = @('Exchange.ManageAsApp') }
            @{ Kind = 'rest'; Endpoint = 'tasks'; Path = '/taskAPI/tenantAdminSettings/Settings'; Name = 'planner-tenant-settings'; Singleton = $true; Permissions = @('Tasks.Read.All') }
        )
        O365PeopleSettings                               = @(
            @{ Kind = 'graph'; Path = '/admin/people/pronouns'; Name = 'people-pronouns'; Singleton = $true; Permissions = @('PeopleSettings.Read.All') }
            @{ Kind = 'graph'; Path = '/admin/people/namePronunciation'; Name = 'people-name-pronunciation'; Singleton = $true; Permissions = @('PeopleSettings.Read.All') }
            @{ Kind = 'graph'; Path = '/admin/people/photoUpdateSettings'; Name = 'people-photo-update-settings'; Singleton = $true; Permissions = @('PeopleSettings.Read.All') }
        )
        O365SearchAndIntelligenceConfigurations          = @(
            @{ Kind = 'graph'; Path = '/organization'; MergeInto = 'graph:organization'; Children = @(
                    @{ Property = 'itemInsights'; Path = '/organization/{id}/settings/itemInsights'; Single = $true }
                    @{ Property = 'peopleInsights'; Path = '/organization/{id}/settings/peopleInsights'; Single = $true }
                ) }
            @{ Kind = 'cmdlet'; Endpoint = 'exchange'; Command = 'Get-MeetingInsightsSettings'; Name = 'meeting-insights-settings'; Singleton = $true; Service = 'exchange'; Permissions = @('Exchange.ManageAsApp') }
        )
        PlacesBuilding                                   = @{ Kind = 'graph'; Path = '/places/microsoft.graph.building' }
        PlacesDesk                                       = @{ Kind = 'graph'; Path = '/places/microsoft.graph.desk' }
        PlacesFloor                                      = @{ Kind = 'graph'; Path = '/places/microsoft.graph.floor' }
        PlacesRoom                                       = @{ Kind = 'graph'; Path = '/places/microsoft.graph.room' }
        PlacesSection                                    = @{ Kind = 'graph'; Path = '/places/microsoft.graph.section' }
        PlacesWorkspace                                  = @{ Kind = 'graph'; Path = '/places/microsoft.graph.workspace' }
        PlacesTenantSettings                             = @{ Kind = 'cmdlet'; Endpoint = 'places'; Command = 'Get-PlacesSettings'; Singleton = $true; Permissions = @('Place.Read.All') }
        VivaEngagementRoleMember                         = @{ Kind = 'graph'; Path = '/employeeExperience/roles'; Name = 'viva-engage-role'; Children = @(@{ Property = 'members'; Path = '/employeeExperience/roles/{id}/members'; Ids = $true }) }

        # Cmdlets the generated noun does not name.
        EXOEOPProtectionPolicyRule                       = @{ Kind = 'cmdlet'; Endpoint = 'exchange'; Command = 'Get-EOPProtectionPolicyRule' }
        EXOSmtpDaneInbound                               = @{ Kind = 'cmdlet'; Endpoint = 'exchange'; Command = 'Get-AcceptedDomain' }
        SPOTenantCdnPolicy                               = @{ Kind = 'cmdlet'; Endpoint = 'sharepoint'; Command = 'Get-PnPTenantCdnPolicies'; Name = 'tenant-cdn-policy' }

        # Resources that read more than their generated cmdlet.
        SPOTenantSettings                                = @(
            @{ Kind = 'cmdlet'; Endpoint = 'sharepoint'; Command = 'Get-PnPTenant' }
            @{ Kind = 'graph'; Path = '/admin/sharepoint/settings'; ApiVersion = 'v1.0'; Name = 'sharepoint-settings'; Singleton = $true; Permissions = @('SharePointTenantSettings.Read.All') }
        )
        ODSettings                                       = @(
            @{ Kind = 'cmdlet'; Endpoint = 'sharepoint'; Command = 'Get-PnPTenant' }
            @{ Kind = 'cmdlet'; Endpoint = 'sharepoint'; Command = 'Get-PnPTenantSyncClientRestriction'; Name = 'tenant-sync-client-restriction'; Singleton = $true }
        )
    }

    # Per type, by group key: graph:<path>, cmdlet:<endpoint>:<command>, rest:<endpoint>:<path> (lowercase, no leading /).
    Types                     = @{
        # Entra ID
        'graph:policies/authenticationmethodspolicy/authenticationmethodconfigurations' = @{
            Name = 'authentication-method-configuration'; NameProperty = 'id'; Enabled = $false
            Restore = @{ create = $null }
            Notes = 'entra/authentication-methods-policy already holds these configurations inline; Graph documents reading them only one by id (policies/authenticationMethodsPolicy/authenticationMethodConfigurations/{id}).'
        }
        'graph:policies/crosstenantaccesspolicy/partners' = @{ Name = 'cross-tenant-access-policy-partner'; Key = 'tenantId'; NameProperty = 'tenantId' }
        'graph:domains' = @{ Name = 'domain'; NameProperty = 'id'; Notes = 'A new domain must be verified (POST /domains/{id}/verify) before it can be used.' }
        'graph:policies/b2bmanagementpolicies' = @{ Singleton = $false; Key = 'id'; NameProperty = 'displayName' }
        'graph:grouplifecyclepolicies' = @{ Singleton = $false; Key = 'id'; NameProperty = 'id' }
        'graph:settings' = @{ Name = 'directory-setting'; Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/directorysetting?view=graph-rest-beta' } }
        'graph:organization' = @{ Name = 'organization'; Restore = @{ create = $null; update = @{ method = 'PATCH'; path = '/organization/{id}' } }; Volatile = @('onPremisesLastSyncDateTime', 'onPremisesLastPasswordSyncDateTime') }
        'graph:identitygovernance/rolemanagementalerts/alertconfigurations' = @{
            Filter = "scopeId eq '/' and scopeType eq 'DirectoryRole'"
            Notes = 'Graph needs the filter scopeId eq ''/'' and scopeType eq ''DirectoryRole'' (400 without it).'
        }
        'graph:identitygovernance/lifecycleworkflows/workflows' = @{
            # The list leaves out each workflow's tasks and executionConditions; reading a workflow by id returns both.
            ReadEach = $true
            Volatile = @('nextScheduleRunDateTime')
            Notes = 'PATCH changes only displayName, description, isEnabled and isSchedulingEnabled. A change to tasks or executionConditions needs a new version of the workflow: POST /identityGovernance/lifecycleWorkflows/workflows/{id}/createNewVersion with the whole workflow. A deleted workflow can be restored from /identityGovernance/lifecycleWorkflows/deletedItems/workflows/{id}/restore within 30 days.'
        }
        'graph:directory/administrativeunits' = @{
            EntraExporter = $true
            Children = @(
                @{ Property = 'members'; Path = '/directory/administrativeUnits/{id}/members'; Select = @('id'); Ids = $true }
                @{ Property = 'scopedRoleMembers'; Path = '/directory/administrativeUnits/{id}/scopedRoleMembers' }
            )
            References = @('$.members[*]', '$.scopedRoleMembers[*].roleMemberInfo.id')
        }
        'graph:identity/conditionalaccess/policies' = @{
            References = @('$.conditions.users.includeUsers[*]', '$.conditions.users.excludeUsers[*]', '$.conditions.users.includeGroups[*]', '$.conditions.users.excludeGroups[*]', '$.conditions.applications.includeApplications[*]', '$.conditions.applications.excludeApplications[*]')
        }
        'graph:identity/b2xuserflows' = @{
            Children = @(
                @{ Property = 'identityProviders'; Path = '/identity/b2xUserFlows/{id}/identityProviders' }
                @{ Property = 'userAttributeAssignments'; Path = '/identity/b2xUserFlows/{id}/userAttributeAssignments' }
                @{ Property = 'apiConnectorConfiguration'; Path = '/identity/b2xUserFlows/{id}/apiConnectorConfiguration'; Single = $true }
                @{ Property = 'languages'; Path = '/identity/b2xUserFlows/{id}/languages' }
            )
            # The identityProviders child holds the social identity providers, with their client secrets.
            Redact = @('clientSecret')
        }
        # Azure AD B2C APIs: a tenant that is not a B2C tenant answers with an AADB2C error, which is read as none configured.
        'graph:identity/apiconnectors' = @{ Redact = @('password', 'pkcs12Value'); IgnoreErrors = @('400 AADB2C99039'); Notes = 'Graph answers 400 AADB2C99039 ("The feature self service sign up is not enabled for the tenant") when the feature is off, which is read as none configured.' }
        'graph:policies/b2cauthenticationmethodspolicy' = @{ IgnoreErrors = @('403 AADB2C'); Notes = 'Azure AD B2C only. Graph answers 403 AADB2C in a tenant that is not a B2C tenant, which is read as none configured.' }
        'graph:identity/identityproviders' = @{ Redact = @('clientSecret') }
        'graph:identity/customauthenticationextensions' = @{ Redact = @('clientSecret', 'password') }
        'graph:identitygovernance/entitlementmanagement/accesspackages' = @{ Expand = @('accessPackageResourceRoleScopes($expand=accessPackageResourceRole,accessPackageResourceScope)') }
        'graph:identitygovernance/entitlementmanagement/connectedorganizations' = @{
            Children = @(
                @{ Property = 'externalSponsors'; Path = '/identityGovernance/entitlementManagement/connectedOrganizations/{id}/externalSponsors'; Select = @('id'); Ids = $true }
                @{ Property = 'internalSponsors'; Path = '/identityGovernance/entitlementManagement/connectedOrganizations/{id}/internalSponsors'; Select = @('id'); Ids = $true }
            )
            References = @('$.externalSponsors[*]', '$.internalSponsors[*]')
        }
        'graph:onpremisespublishingprofiles/applicationproxy/connectorgroups' = @{
            Name = 'application-proxy-connector-group'; NameProperty = 'name'
            Children = @(
                @{ Property = 'members'; Path = '/onPremisesPublishingProfiles/applicationProxy/connectorGroups/{id}/members'; Select = @('id'); Ids = $true; IgnoreErrors = @('ConnectorGroup_NotFound') }
                @{ Property = 'applications'; Path = '/onPremisesPublishingProfiles/applicationProxy/connectorGroups/{id}/applications'; Select = @('id'); Ids = $true; IgnoreErrors = @('ApplicationsForGroup_NotFound') }
            )
        }
        'graph:policies/rolemanagementpolicies' = @{
            Enabled = $false
            Notes = 'Graph needs a filter on one group: scopeId eq ''<group id>'' and scopeType eq ''Group''. Reading it needs the ids of the PIM-enabled groups first. The directory-role policies are entra/role-management-policy.'
            Restore = @{ create = $null; update = @{ method = 'PATCH'; path = '/policies/roleManagementPolicies/{id}/rules/{ruleId}' } }
        }
        'graph:rolemanagement/directory/roleassignmentschedules' = @{ Volatile = @('scheduleInfo.startDateTime'); References = @('$.principalId'); Restore = @{ create = @{ method = 'POST'; path = '/roleManagement/directory/roleAssignmentScheduleRequests' }; update = $null; docs = 'https://learn.microsoft.com/graph/api/resources/unifiedroleassignmentschedule?view=graph-rest-beta' } }
        'graph:rolemanagement/directory/roleeligibilityschedules' = @{ Volatile = @('scheduleInfo.startDateTime'); References = @('$.principalId'); Restore = @{ create = @{ method = 'POST'; path = '/roleManagement/directory/roleEligibilityScheduleRequests' }; update = $null; docs = 'https://learn.microsoft.com/graph/api/resources/unifiedroleeligibilityschedule?view=graph-rest-beta' } }
        'graph:rolemanagement/entitlementmanagement/roleassignments' = @{ References = @('$.principalId') }
        'graph:applications' = @{ NameProperty = 'displayName'; Expand = @('federatedIdentityCredentials'); Headers = @{ ConsistencyLevel = 'eventual' }; Restore = @{ create = $null; update = @{ method = 'PATCH'; path = '/applications/{id}/federatedIdentityCredentials/{credentialId}' } } }
        'graph:external/connections' = @{ NameProperty = 'name'; Children = @(@{ Property = 'schema'; Path = '/external/connections/{id}/schema'; Single = $true }) }

        'graph:policies/featurerolloutpolicies' = @{ Children = @(@{ Property = 'appliesTo'; Path = '/policies/featureRolloutPolicies/{id}/appliesTo'; Select = @('id'); Ids = $true }); References = @('$.appliesTo[*]') }

        # Global Secure Access
        'graph:networkaccess/cloudfirewallpolicies' = @{ Name = 'cloud-firewall-policy'; NameProperty = 'name'; Children = @(@{ Property = 'policyRules'; Path = '/networkAccess/cloudFirewallPolicies/{id}/policyRules' }) }
        'graph:networkaccess/threatintelligencepolicies' = @{ Name = 'threat-intelligence-policy'; NameProperty = 'name'; Children = @(@{ Property = 'policyRules'; Path = '/networkAccess/threatIntelligencePolicies/{id}/policyRules' }) }
        'graph:networkaccess/settings/conditionalaccess' = @{ Name = 'conditional-access-settings' }
        'graph:networkaccess/settings/crosstenantaccess' = @{ Name = 'cross-tenant-access-settings' }
        'graph:networkaccess/connectivity/remotenetworks' = @{ NameProperty = 'name'; Expand = @('deviceLinks'); Redact = @('preSharedKey') }
        'graph:networkaccess/filteringpolicies' = @{ NameProperty = 'name' }
        'graph:networkaccess/filteringprofiles' = @{ NameProperty = 'name'; Expand = @('policies') }
        'graph:networkaccess/forwardingprofiles' = @{ Name = 'forwarding-profile'; NameProperty = 'name'; Expand = @('policies') }
        'graph:networkaccess/forwardingpolicies' = @{ Name = 'forwarding-policy'; NameProperty = 'name'; Expand = @('policyRules') }

        # Intune
        'graph:devicemanagement/configurationpolicies' = @{
            Name = 'configuration-policy'; DisplayName = 'Settings catalog and endpoint security policy'; NameProperty = 'name'
            Children = @(@{ Property = 'settings'; Path = '/deviceManagement/configurationPolicies/{id}/settings' })
            Volatile = @('settingCount', 'isAssigned')
        }
        'graph:devicemanagement/deviceconfigurations' = @{ Name = 'device-configuration'; Volatile = @('version'); Redact = @('kioskModeExitCode', 'password', 'preSharedKey', 'sharedSecret') }
        'graph:devicemanagement/devicecompliancepolicies' = @{ Name = 'device-compliance-policy'; Volatile = @('version'); Expand = @('scheduledActionsForRule($expand=scheduledActionConfigurations)') }
        'graph:devicemanagement/deviceenrollmentconfigurations' = @{ Name = 'device-enrollment-configuration' }
        'graph:devicemanagement/reusablepolicysettings' = @{ Name = 'reusable-policy-setting'; NoAssignments = $true }
        'graph:devicemanagement/settings' = @{ Name = 'device-management-settings'; Singleton = $true; DisplayName = 'Intune tenant settings' }
        # The list of scripts leaves out the content of each script, so each one is read again by id.
        'graph:devicemanagement/devicehealthscripts' = @{ Name = 'device-health-script'; ReadEach = $true; Notes = 'detectionScriptContent and remediationScriptContent are Base64. Graph returns them only when one script is read by id.' }
        'graph:devicemanagement/devicemanagementscripts' = @{ Assignments = $true; ReadEach = $true; Notes = 'scriptContent is Base64. Graph returns it only when one script is read by id.' }
        'graph:devicemanagement/deviceshellscripts' = @{ Assignments = $true; ReadEach = $true; Notes = 'scriptContent is Base64. Graph returns it only when one script is read by id.' }
        'graph:devicemanagement/devicecompliancescripts' = @{ Assignments = $true; ReadEach = $true; Notes = 'detectionScriptContent is Base64. Graph returns it only when one script is read by id.' }
        'graph:devicemanagement/grouppolicyconfigurations' = @{ Children = @(@{ Property = 'definitionValues'; Path = '/deviceManagement/groupPolicyConfigurations/{id}/definitionValues'; Expand = @('definition($select=id,classType,displayName,categoryPath)', 'presentationValues($expand=presentation)') }) }
        'graph:deviceappmanagement/mobileappconfigurations' = @{ Name = 'mobile-app-configuration' }
        'graph:deviceappmanagement/mobileapps' = @{ Name = 'catalog-app'; DisplayName = 'Windows catalog app'; Filter = "isof('microsoft.graph.win32CatalogApp') or isof('microsoft.graph.windowsAutoUpdateCatalogApp')"; Restore = @{ docs = $null } }
        'graph:devicemanagement/windowsautopilotdeploymentprofiles' = @{ Name = 'windows-autopilot-deployment-profile' }
        'graph:devicemanagement/windowsdriverupdateprofiles' = @{ Assignments = $true }
        'graph:devicemanagement/windowsqualityupdatepolicies' = @{ Assignments = $true }
        # The list rejects $expand=items (400); the items are read for each policy set instead.
        'graph:deviceappmanagement/policysets' = @{ Assignments = $true; Children = @(@{ Property = 'items'; Path = '/deviceAppManagement/policySets/{id}/items' }) }
        'graph:deviceappmanagement/mdmwindowsinformationprotectionpolicies' = @{ Assignments = $true }
        # Windows 365: a tenant with no Windows 365 licence answers 403 accessDenied even with CloudPC.Read.All, which is
        # read as notLicensed. (A connection without the permission gets the same answer; the gap's detail says so.)
        'graph:devicemanagement/virtualendpoint/onpremisesconnections' = @{ Redact = @('adDomainPassword'); NotLicensedErrors = @('403 accessDenied') }
        'graph:devicemanagement/virtualendpoint/provisioningpolicies' = @{ Assignments = $true; NotLicensedErrors = @('403 accessDenied') }
        'graph:devicemanagement/virtualendpoint/usersettings' = @{ Assignments = $true; NotLicensedErrors = @('403 accessDenied') }
        'graph:devicemanagement/monitoring/alertrules' = @{ NotLicensedErrors = @('403 accessDenied') }
        'graph:rolemanagement/cloudpc/roleassignments' = @{ NotLicensedErrors = @('403 accessDenied') }
        'graph:rolemanagement/cloudpc/roledefinitions' = @{ NotLicensedErrors = @('403 accessDenied') }
        # The list returns configurationFileContent empty.
        'graph:devicemanagement/hardwareconfigurations' = @{ Assignments = $true; ReadEach = $true; Notes = 'configurationFileContent is Base64. Graph returns it only when one configuration is read by id.' }
        # The apps a policy covers are not in the policy itself.
        'graph:deviceappmanagement/androidmanagedappprotections' = @{ Children = @(@{ Property = 'apps'; Path = '/deviceAppManagement/androidManagedAppProtections/{id}/apps' }) }
        'graph:deviceappmanagement/iosmanagedappprotections' = @{ Children = @(@{ Property = 'apps'; Path = '/deviceAppManagement/iosManagedAppProtections/{id}/apps' }) }
        'graph:deviceappmanagement/windowsmanagedappprotections' = @{ Children = @(@{ Property = 'apps'; Path = '/deviceAppManagement/windowsManagedAppProtections/{id}/apps' }) }
        'graph:deviceappmanagement/targetedmanagedappconfigurations' = @{ Children = @(@{ Property = 'apps'; Path = '/deviceAppManagement/targetedManagedAppConfigurations/{id}/apps' }) }
        # $select leaves out lastModifiedDateTime, which Graph sets to the time of the read.
        'graph:devicemanagement/notificationmessagetemplates' = @{ Children = @(@{ Property = 'localizedNotificationMessages'; Path = '/deviceManagement/notificationMessageTemplates/{id}/localizedNotificationMessages'; Select = @('id', 'locale', 'subject', 'messageTemplate', 'isDefault') }) }
        'graph:devicemanagement/appleuserinitiatedenrollmentprofiles' = @{ Assignments = $true }
        'graph:devicemanagement/rolescopetags' = @{ NoAssignments = $true; Expand = @('assignments'); References = @('$.assignments[*].target.groupId'); Zta = $true }
        'graph:devicemanagement/applepushnotificationcertificate' = @{ Singleton = $true; Volatile = @('id') }
        'graph:devicemanagement/androidmanagedstoreaccountenterprisesettings' = @{ Singleton = $true }
        'graph:devicemanagement/importeddeviceidentities' = @{ Singleton = $false; Key = 'id'; NameProperty = 'importedDeviceIdentifier'; Restore = @{ create = @{ method = 'POST'; path = '/deviceManagement/importedDeviceIdentities/importDeviceIdentityList' }; update = $null } }
        'graph:policies/mobileappmanagementpolicies' = @{ Singleton = $false; Key = 'id'; NameProperty = 'displayName'; Permissions = @('Policy.Read.All') }
        'graph:policies/mobiledevicemanagementpolicies' = @{ Singleton = $false; Key = 'id'; NameProperty = 'displayName'; Permissions = @('Policy.Read.All') }
        'graph:devicemanagement/roleassignments' = @{ References = @('$.scopeMembers[*]', '$.members[*]') }

        # Azure Resource Manager, Microsoft Fabric and the Power Platform admin API, read by Backup-MtTenant with the
        # connection Connect-Maester -Service Azure makes (Read-MtBackupRestType).
        'rest:fabric:v1/admin/tenantsettings' = @{ Enabled = $true; Maester = $true
            Notes = 'Every Fabric tenant setting with the security groups it applies to and excludes. Needs the Fabric administrator role (Global Reader cannot read the Fabric admin API).' }
        'rest:powerPlatform:providers/microsoft.businessappplatform/scopes/admin/apipolicies' = @{ Enabled = $true; Maester = $true
            Children = @(
                @{ Property = 'connectorConfigurations'; Path = '/providers/PowerPlatform.Governance/v1/tenants/{tenantId}/policies/{id}/policyconnectorconfigurations'; IgnoreErrors = @('404') }
                @{ Property = 'urlPatterns'; Path = '/providers/PowerPlatform.Governance/v1/tenants/{tenantId}/policies/{id}/urlPatterns'; IgnoreErrors = @('404') }
            )
            Notes = 'Data loss prevention policies with their connector groups, connector configurations (endpoint filtering, action rules) and custom connector URL patterns. Needs the Power Platform administrator role.' }
        'rest:powerPlatform:providers/powerplatform.governance/v1/tenants/{tenantid}/tenantisolationpolicy' = @{ Enabled = $true; Maester = $true; Query = @{ 'api-version' = '2020-06-01' }; IgnoreErrors = @('404')
            Notes = 'The cross-tenant isolation switch and its inbound and outbound allow list. A tenant that never set it answers 404, stored as not configured.' }
        'rest:azureResourceManager:providers/microsoft.aadiam/diagnosticsettings' = @{ Enabled = $true
            Notes = 'Where Entra ID sends its sign-in and audit logs (Log Analytics, storage, event hub). Deleting these stops the logs reaching the SIEM. Needs a role that reads microsoft.aadiam, such as Security Reader.' }
        'rest:azureResourceManager:providers/microsoft.aadcustomsecurityattributesdiagnosticsettings/diagnosticsettings' = @{ Enabled = $true }
        'rest:azureResourceManager:providers/microsoft.intune/diagnosticsettings' = @{ Enabled = $true }
        'rest:azureResourceManager:{scope}/providers/microsoft.authorization/roleassignmentschedules' = @{ Enabled = $true; Scope = @('managementGroup', 'subscription')
            Query = @{ 'api-version' = '2020-10-01'; '$filter' = 'atScope()' }; NameProperty = 'properties.expandedProperties.roleDefinition.displayName'
            Notes = 'Active PIM assignments of Azure roles at each management group and subscription the connection sees.' }
        'rest:azureResourceManager:{scope}/providers/microsoft.authorization/roleeligibilityschedules' = @{ Enabled = $true; Scope = @('managementGroup', 'subscription')
            Query = @{ 'api-version' = '2020-10-01'; '$filter' = 'atScope()' }; NameProperty = 'properties.expandedProperties.roleDefinition.displayName'
            Notes = 'Eligible PIM assignments of Azure roles at each management group and subscription the connection sees.' }

        # Copilot
        # Graph has no list of these settings: each supported setting is read by its friendly id, a 404 (an id Graph no
        # longer supports) is not configured. CopilotPolicySettings.Read is delegated only, so an app cannot read them.
        # https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/resources/copilotpolicysetting
        'graph:copilot/admin/policysettings' = @{
            Name = 'policy-setting'; DisplayName = 'Copilot policy setting'; NameProperty = 'id'
            KeyList = @('microsoft.copilot.copilotchatpinning', 'microsoft.copilot.blockaccesstoopenfiles', 'microsoft.copilot.imagegeneration', 'microsoft.copilot.allowwebsearch', 'microsoft.copilot.allowinadmincenters')
            IgnoreErrors = @('404 notFound'); Permissions = @('CopilotPolicySettings.Read')
            Restore = @{ docs = 'https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/resources/copilotpolicysetting'; create = $null; update = @{ method = 'PATCH'; path = '/copilot/admin/policySettings/{id}' } }
            Notes = 'Graph has no list operation: each supported setting is read by its id (GET /copilot/admin/policySettings/{id}), and only tenant-level policies are returned. CopilotPolicySettings.Read is a delegated permission only, so an app sign-in cannot read this type.'
        }

        # Exchange Online
        'cmdlet:exchange:get-mobiledevicemailboxpolicy' = @{ Name = 'mobile-device-mailbox-policy' }
        'cmdlet:exchange:get-accepteddomain' = @{ Name = 'accepted-domain' }
        # Exchange answers 404 ("The operation couldn't be performed because object ... couldn't be found") when the
        # tenant has no application access policy.
        'cmdlet:exchange:get-applicationaccesspolicy' = @{ IgnoreErrors = @('404') }
        'cmdlet:exchange:get-organizationconfig' = @{ Name = 'organization-config'; Singleton = $true }

        # SharePoint and OneDrive
        'cmdlet:sharepoint:get-pnptenant' = @{ Name = 'tenant'; DisplayName = 'SharePoint and OneDrive tenant settings'; Singleton = $true; Volatile = @('StorageQuota', 'StorageQuotaAllocated', 'ResourceQuota', 'ResourceQuotaAllocated', 'ArchivedFileStorageUsageMB', 'BonusStorageQuotaMB', 'UnlicensedOneDriveForBusinessTenantMetricsData', 'StreamLaunchConfigLastUpdated', 'StreamLaunchConfigUpdateCount') }
        'cmdlet:sharepoint:get-pnphubsite' = @{ Key = 'ID'; NameProperty = 'Title' }
        'cmdlet:sharepoint:get-pnpsitedesign' = @{ Key = 'Id'; NameProperty = 'Title' }
        'cmdlet:sharepoint:get-pnpsitedesignrights' = @{ Key = 'PrincipalName'; NameProperty = 'DisplayName'; Notes = 'Get-PnPSiteDesignRights reads the rights of one site design (-Identity <site design id>); read it for each sharepoint/site-design.' }
        'cmdlet:sharepoint:get-pnptenantcdnenabled' = @{ Name = 'tenant-cdn-enabled'; Key = 'CdnType'; NameProperty = 'CdnType'; Notes = 'Read once per CDN type: -CdnType Public and -CdnType Private.' }
        'cmdlet:sharepoint:get-pnptenantcdnpolicies' = @{ Key = 'CdnType'; NameProperty = 'CdnType'; Notes = 'Read once per CDN type: -CdnType Public and -CdnType Private.' }
        'cmdlet:sharepoint:get-pnpsearchconfiguration' = @{ Name = 'search-configuration'; Singleton = $true; Parameters = @{ Scope = 'Subscription' } }
    }

    # Configuration endpoints that Microsoft365DSC does not read: those CIPP reads (Cipp; URLs only, CIPP is AGPL) and
    # those Maester's checks and the Zero Trust Assessment read (Maester, Zta), and those taken from Microsoft's own API
    # reference (Learn). An extra source can carry its type's facts itself (Filter, Expand, Headers, Children, Volatile,
    # Redact, Restore, Notes, Tier, Category, Enabled, IgnoreErrors, NotLicensedErrors, KeyList, Top, CloudOnly, Delta, and
    # for rest Query, Method, List, Scope);
    # Group gives a second type on a path another type reads its own group key.
    Extras                    = @(
        @{ Kind = 'graph'; Cipp = $true; Service = 'entra'; Path = '/admin/entra/uxSetting'; Name = 'admin-ux-setting'; DisplayName = 'Entra admin center UX setting'; Singleton = $true; Permissions = @('Policy.Read.All') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'graph'; Path = '/admin/forms/settings' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'graph'; Path = '/admin/people/namePronunciation' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'graph'; Path = '/admin/people/photoUpdateSettings' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'graph'; Path = '/admin/reportSettings' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'sharepoint'; Path = '/admin/sharepoint/settings' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'copilot'; Path = '/copilot/admin/policySettings' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'copilot'; Path = '/copilot/admin/settings/limitedMode'; Name = 'limited-mode'; DisplayName = 'Copilot limited mode'; Singleton = $true; Permissions = @('CopilotSettings-LimitedMode.Read') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'copilot'; Path = '/copilot/admin/catalog/packages'; Name = 'catalog-package'; DisplayName = 'Copilot agent catalogue package'; Permissions = @('CopilotPackages.Read.All') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'global-secure-access'; Path = '/networkAccess/settings/customBlockPage'; Name = 'custom-block-page'; Singleton = $true; Permissions = @('NetworkAccess.Read.All') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'entra'; Path = '/policies/b2bManagementPolicies/default'; MergeInto = 'graph:policies/b2bmanagementpolicies' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'entra'; Path = '/policies/crossTenantAccessPolicy/default/m365Capabilities'; Name = 'cross-tenant-access-m365-capabilities'; DisplayName = 'Cross-tenant Microsoft 365 capabilities'; Singleton = $true; Permissions = @('Policy.Read.All') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'entra'; Path = '/policies/mfaServicePolicy'; Name = 'mfa-service-policy'; Singleton = $true; Permissions = @('Policy.Read.All') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'entra'; Path = '/directory/recommendationConfiguration'; Name = 'recommendation-configuration'; DisplayName = 'Entra recommendations configuration'; Singleton = $true; Permissions = @('DirectoryRecommendations.Read.All') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'exchange'; Path = '/roleManagement/exchange/roleDefinitions'; Name = 'role-definition'; DisplayName = 'Exchange role definition'; Permissions = @('RoleManagement.Read.Exchange') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'intune'; Path = '/deviceManagement/reusablePolicySettings' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'intune'; Path = '/deviceManagement/windowsDriverUpdateProfiles' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'intune'; Path = '/deviceManagement/windowsQualityUpdatePolicies' }
        @{ Kind = 'graph'; Cipp = $true; Service = 'intune'; Path = '/deviceManagement/hardwareConfigurations'; Name = 'hardware-configuration'; DisplayName = 'BIOS and hardware configuration'; Permissions = @('DeviceManagementConfiguration.Read.All') }
        @{ Kind = 'graph'; Cipp = $true; Service = 'intune'; Path = '/deviceManagement/appleUserInitiatedEnrollmentProfiles'; Name = 'apple-user-initiated-enrollment-profile'; Permissions = @('DeviceManagementServiceConfig.Read.All') }

        # Configuration endpoints Maester's checks (Maester) and the Zero Trust Assessment (Zta) read that the catalogue
        # lacked (/mnt/project-files/backup/graph-reads-inventory.csv, class config-missing).
        # Entra ID
        @{ Kind = 'graph'; Maester = $true; Zta = $true; Service = 'entra'; Path = '/roleManagement/directory/roleDefinitions'; ApiVersion = 'v1.0'; Name = 'role-definition'; DisplayName = 'Entra custom role definition'; Filter = 'isBuiltIn eq false'; Permissions = @('RoleManagement.Read.Directory')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/unifiedroledefinition' }
            Notes = 'Custom roles only; built-in roles are the same in every tenant. Microsoft365DSC has this as AADRoleDefinition, a Data resource.' }
        @{ Kind = 'graph'; Maester = $true; Zta = $true; Service = 'entra'; Path = '/policies/roleManagementPolicies'; ApiVersion = 'v1.0'; Group = 'graph:policies/rolemanagementpolicies#directory-role'; Name = 'role-management-policy'; DisplayName = 'Directory role PIM policy'; NameProperty = 'id'
            Filter = "scopeId eq '/' and scopeType eq 'DirectoryRole'"; Expand = @('rules'); Volatile = @('lastModifiedBy'); Permissions = @('RoleManagementPolicy.Read.Directory')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/unifiedrolemanagementpolicy'; create = $null; update = @{ method = 'PATCH'; path = '/policies/roleManagementPolicies/{id}/rules/{ruleId}' } }
            Notes = 'Graph needs the filter scopeId eq ''/'' and scopeType eq ''DirectoryRole''. The rules (approval, activation, notification, expiration) come in the same read ($expand=rules). Graph creates one policy per role; a restore patches its rules. entra/role-management-policy-assignment says which role each policy is for. Microsoft365DSC has this as AADRoleSetting, a Data resource.' }
        @{ Kind = 'graph'; Maester = $true; Zta = $true; Service = 'entra'; Path = '/policies/roleManagementPolicyAssignments'; ApiVersion = 'v1.0'; Name = 'role-management-policy-assignment'; DisplayName = 'Directory role PIM policy assignment'
            Filter = "scopeId eq '/' and scopeType eq 'DirectoryRole'"; NameProperty = 'roleDefinitionId'; Permissions = @('RoleManagementPolicy.Read.Directory')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/unifiedrolemanagementpolicyassignment'; create = $null; update = $null }
            Notes = 'Graph needs the filter scopeId eq ''/'' and scopeType eq ''DirectoryRole''. Links each directory role to its PIM policy; Graph keeps one per role and they cannot be created or changed.' }
        @{ Kind = 'graph'; Zta = $true; Service = 'entra'; Path = '/identityGovernance/privilegedAccess/group/eligibilitySchedules'; ApiVersion = 'v1.0'; Name = 'group-pim-eligibility-schedule'; DisplayName = 'Group PIM eligibility schedule'
            Tier = 'directory'; Category = 'Groups'; Enabled = $false; NameProperty = 'id'; Volatile = @('scheduleInfo.startDateTime'); References = @('$.principalId', '$.groupId'); Permissions = @('PrivilegedEligibilitySchedule.Read.AzureADGroup')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/privilegedaccessgroupeligibilityschedule'; create = @{ method = 'POST'; path = '/identityGovernance/privilegedAccess/group/eligibilityScheduleRequests' }; update = $null }
            Notes = 'Directory tier: who may activate membership or ownership of a group, like a group''s members. Graph needs a filter on groupId or principalId and answers 400 ResourceTypeNotSupported for a group that is not onboarded to PIM, so reading it needs the PIM-onboarded groups first; not collected yet.' }
        @{ Kind = 'graph'; Zta = $true; Service = 'entra'; Path = '/identityGovernance/privilegedAccess/group/assignmentSchedules'; ApiVersion = 'v1.0'; Name = 'group-pim-assignment-schedule'; DisplayName = 'Group PIM assignment schedule'
            Tier = 'directory'; Category = 'Groups'; Enabled = $false; NameProperty = 'id'; Volatile = @('scheduleInfo.startDateTime'); References = @('$.principalId', '$.groupId'); Permissions = @('PrivilegedAssignmentSchedule.Read.AzureADGroup')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/privilegedaccessgroupassignmentschedule'; create = @{ method = 'POST'; path = '/identityGovernance/privilegedAccess/group/assignmentScheduleRequests' }; update = $null }
            Notes = 'Directory tier: time-bound group membership or ownership, like a group''s members. Graph needs a filter on groupId or principalId and answers 400 ResourceTypeNotSupported for a group that is not onboarded to PIM, so reading it needs the PIM-onboarded groups first; not collected yet.' }
        @{ Kind = 'graph'; Maester = $true; Zta = $true; Service = 'entra'; Path = '/roleManagement/directory/resourceNamespaces/microsoft.directory/resourceActions'; Name = 'protected-action'; DisplayName = 'Protected action'
            Filter = 'authenticationContextId ne null'; Select = @('id', 'name', 'description', 'authenticationContextId', 'isAuthenticationContextSettable'); NameProperty = 'name'; Permissions = @('RoleManagement.Read.Directory')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/unifiedrbacresourceaction?view=graph-rest-beta'; create = $null; update = @{ method = 'PATCH'; path = '/roleManagement/directory/resourceNamespaces/microsoft.directory/resourceActions/{id}' } }
            Notes = 'Only the directory resource actions that have an authentication context (protected actions); a restore sets authenticationContextId on each.' }
        @{ Kind = 'graph'; Maester = $true; Service = 'entra'; Path = '/identity/conditionalAccess/plans'; Name = 'conditional-access-plan'; DisplayName = 'Conditional Access plan'; Permissions = @('Policy.Read.All')
            Children = @(@{ Property = 'rules'; Path = '/identity/conditionalAccess/plans/{id}/rules' })
            Notes = 'Preview. A plan holds shared conditions and rules that Graph turns into Conditional Access policies.' }
        @{ Kind = 'graph'; Maester = $true; Service = 'entra'; Path = '/identity/conditionalAccess/settings'; Name = 'conditional-access-settings'; DisplayName = 'Conditional Access settings'; Singleton = $true; Permissions = @('Policy.Read.All') }
        @{ Kind = 'graph'; Maester = $true; Zta = $true; Service = 'entra'; Path = '/identityGovernance/accessReviews/definitions'; ApiVersion = 'v1.0'; Name = 'access-review-definition'; DisplayName = 'Access review definition'
            Volatile = @('status'); Permissions = @('AccessReview.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/accessreviewscheduledefinition' }
            Notes = 'Microsoft365DSC has this as AADAccessReviewDefinition, a Data resource.' }
        @{ Kind = 'graph'; Maester = $true; Service = 'entra'; Path = '/directory/onPremisesSynchronization'; ApiVersion = 'v1.0'; Name = 'on-premises-synchronization'; DisplayName = 'On-premises synchronization settings'; NameProperty = 'id'; Permissions = @('OnPremDirectorySynchronization.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/onpremisesdirectorysynchronization'; create = $null; update = @{ method = 'PATCH'; path = '/directory/onPremisesSynchronization/{id}' } } }
        @{ Kind = 'graph'; Maester = $true; Service = 'entra'; Path = '/identity/authenticationEventsFlows'; Name = 'authentication-events-flow'; DisplayName = 'External ID user flow'; Permissions = @('EventListener.Read.All')
            IgnoreErrors = @('403 AADB2C'); Notes = 'Graph answers 403 AADB2C in a tenant that has no External ID user flows (a workforce tenant), which is read as none configured.'
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/authenticationeventsflow?view=graph-rest-beta' } }
        @{ Kind = 'graph'; Maester = $true; Service = 'entra'; Path = '/identityProtection/settings/notifications'; Name = 'identity-protection-notification-setting'; DisplayName = 'ID Protection notification settings'; Singleton = $true; Permissions = @('IdentityNotifications.Read.All') }
        @{ Kind = 'graph'; Maester = $true; Service = 'entra'; Path = '/directory/tenantGovernance/governanceRelationships'; ApiVersion = 'v1.0'; Name = 'tenant-governance-relationship'; DisplayName = 'Tenant governance relationship'; Permissions = @('TenantGovernance-Relationship.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/tenantgovernanceservices-governancerelationship'; create = $null; update = $null }
            Notes = 'A relationship is set up through a governance invitation and request between the two tenants, not created directly.' }

        # Global Secure Access
        @{ Kind = 'graph'; Maester = $true; Zta = $true; Service = 'global-secure-access'; Path = '/applications'; Group = 'graph:applications#private-access'; Name = 'private-access-application'; DisplayName = 'Private Access and Quick Access application'
            Filter = "tags/any(t:t eq 'NetworkAccessQuickAccessApplication') or tags/any(t:t eq 'PrivateAccessNonWebApplication')"; Select = @('id', 'appId', 'displayName', 'tags'); Headers = @{ ConsistencyLevel = 'eventual' }
            Children = @(
                @{ Property = 'onPremisesPublishing'; Path = '/applications/{id}/onPremisesPublishing'; Single = $true }
                @{ Property = 'applicationSegments'; Path = '/applications/{id}/onPremisesPublishing/segmentsConfiguration/microsoft.graph.ipSegmentConfiguration/applicationSegments' }
                @{ Property = 'connectorGroup'; Path = '/applications/{id}/connectorGroup'; Single = $true; IgnoreErrors = @('Request_ResourceNotFound', 'ResourceNotFound') }
            )
            Redact = @('verifiedCustomDomainPasswordCredential', 'verifiedCustomDomainKeyCredential'); Permissions = @('Application.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/onpremisespublishing?view=graph-rest-beta'; create = $null; update = @{ method = 'PATCH'; path = '/applications/{id}/onPremisesPublishing' } }
            Notes = 'Only the app registrations Global Secure Access made for Quick Access and Private Access apps (by tag), with their segments and connector group. A restore patches onPremisesPublishing and adds segments with POST .../applicationSegments.' }
        @{ Kind = 'graph'; Zta = $true; Service = 'global-secure-access'; Path = '/networkAccess/tlsInspectionPolicies'; Name = 'tls-inspection-policy'; DisplayName = 'TLS inspection policy'; NameProperty = 'name'; Expand = @('policyRules'); Permissions = @('NetworkAccess.Read.All') }
        @{ Kind = 'graph'; Zta = $true; Service = 'global-secure-access'; Path = '/networkAccess/tls/externalCertificateAuthorityCertificates'; Name = 'tls-certificate'; DisplayName = 'TLS inspection CA certificate'; NameProperty = 'name'; Volatile = @('status'); Permissions = @('NetworkAccess.Read.All')
            IgnoreErrors = @('404 NotFound')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/networkaccess-externalcertificateauthoritycertificate?view=graph-rest-beta'; update = $null }
            Notes = 'Holds only public material: the signed certificate, its chain and the CSR. The private key never leaves the service, so a restore creates a new CA (POST), which returns a new CSR to sign and upload (PATCH). Graph answers 404 NotFound when TLS inspection was never set up in the tenant, which is read as none configured.' }
        @{ Kind = 'graph'; Zta = $true; Service = 'global-secure-access'; Path = '/networkAccess/filePolicies'; Name = 'file-policy'; DisplayName = 'File policy'; NameProperty = 'name'; Permissions = @('NetworkAccess.Read.All') }
        @{ Kind = 'graph'; Zta = $true; Service = 'global-secure-access'; Path = '/networkAccess/promptPolicies'; Name = 'prompt-policy'; DisplayName = 'Prompt policy'; NameProperty = 'name'; Permissions = @('NetworkAccess.Read.All') }
        @{ Kind = 'graph'; Zta = $true; Service = 'global-secure-access'; Path = '/networkAccess/privateNetworks'; Name = 'private-network'; DisplayName = 'Private network'; NameProperty = 'name'; Permissions = @('NetworkAccess.Read.All') }

        # Intune
        @{ Kind = 'graph'; Maester = $true; Zta = $true; Service = 'intune'; Path = '/deviceManagement/operationApprovalPolicies'; Name = 'multi-admin-approval-policy'; DisplayName = 'Multi Admin Approval policy'; NoAssignments = $true; ReadEach = $true; References = @('$.approverGroupIds[*]'); Permissions = @('DeviceManagementRBAC.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/intune-rbac-operationapprovalpolicy?view=graph-rest-beta' } }
        @{ Kind = 'graph'; Zta = $true; Service = 'intune'; Path = '/deviceManagement/intents'; Name = 'endpoint-security-intent'; DisplayName = 'Endpoint security and security baseline policy (template-based)'; Assignments = $true; Permissions = @('DeviceManagementConfiguration.Read.All')
            Children = @(@{ Property = 'settings'; Path = '/deviceManagement/intents/{id}/settings' })
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/intune-deviceintent-devicemanagementintent?view=graph-rest-beta'; create = @{ method = 'POST'; path = '/deviceManagement/templates/{templateId}/createInstance' } }
            Notes = 'The older template-based endpoint security policies and security baselines. A new one is made from its template (POST /deviceManagement/templates/{templateId}/createInstance with the settings); settings change with POST /deviceManagement/intents/{id}/updateSettings.' }
        @{ Kind = 'graph'; Maester = $true; Zta = $true; Service = 'intune'; Path = '/deviceManagement/depOnboardingSettings'; Name = 'apple-dep-onboarding-setting'; DisplayName = 'Apple automated device enrollment token'; NameProperty = 'tokenName'; Expand = @('enrollmentProfiles'); NoAssignments = $true
            Volatile = @('lastSyncTriggeredDateTime', 'lastSuccessfulSyncDateTime', 'lastSyncErrorCode', 'syncedDeviceCount'); Permissions = @('DeviceManagementServiceConfig.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/intune-enrollment-deponboardingsetting?view=graph-rest-beta'; create = $null }
            Notes = 'The token itself comes from Apple Business Manager and is uploaded again in a restore; the enrollment profiles can then be recreated with POST .../depOnboardingSettings/{id}/enrollmentProfiles.' }
        @{ Kind = 'graph'; Maester = $true; Service = 'intune'; Path = '/deviceAppManagement/vppTokens'; Name = 'apple-vpp-token'; DisplayName = 'Apple VPP token'; NoAssignments = $true; Redact = @('token')
            Volatile = @('lastSyncDateTime', 'lastSyncStatus'); Permissions = @('DeviceManagementServiceConfig.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/intune-onboarding-vpptoken?view=graph-rest-beta'; create = $null }
            Notes = 'The token value is redacted; a restore uploads the token from Apple Business Manager again.' }
        @{ Kind = 'graph'; Maester = $true; Service = 'intune'; Path = '/deviceManagement/ndesConnectors'; Name = 'ndes-connector'; DisplayName = 'Certificate connector (NDES)'; NoAssignments = $true
            Volatile = @('lastConnectionDateTime', 'state', 'connectorVersion'); Permissions = @('DeviceManagementConfiguration.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/intune-deviceconfig-ndesconnector?view=graph-rest-beta'; create = $null; update = $null }
            Notes = 'Inventory only: a connector registers itself when it is installed on a server.' }

        # Defender
        @{ Kind = 'graph'; Zta = $true; Service = 'defender'; Path = '/security/attackSimulation/simulationAutomations'; Name = 'attack-simulation-automation'; DisplayName = 'Attack simulation automation'
            Volatile = @('lastRunDateTime', 'nextRunDateTime'); Permissions = @('AttackSimulation.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/simulationautomation?view=graph-rest-beta'; create = $null; update = $null }
            Notes = 'Graph only reads simulation automations; they are recreated in the Defender portal.' }

        # Microsoft 365 (unified tenant configuration management)
        @{ Kind = 'graph'; Maester = $true; Service = 'graph'; Path = '/admin/configurationManagement/configurationMonitors'; ApiVersion = 'v1.0'; Name = 'configuration-monitor'; DisplayName = 'Configuration monitor'; Permissions = @('ConfigurationMonitoring.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/configurationmonitor' } }

        # Directory tier: the large data sets (docs/proposals/maester-backup.md, section 1; website/docs/backup/index.md,
        # "Large data sets"). Read only when the run asks for them: Backup-MtTenant -All, or -Type with the entry's Category (Users,
        # Groups...) or its type. Each relationship is stored once, on the
        # side that owns it, as sorted ids (a group's members and owners); the reverse edges (memberOf, ownedObjects,
        # transitive membership) are never read, since they follow from the snapshot. $select keeps a type to its
        # configuration and leaves out what changes on its own (sign-in activity, last password change, sync times).
        @{ Kind = 'graph'; Service = 'entra'; Path = '/users'; ApiVersion = 'v1.0'; Name = 'user'; DisplayName = 'User'; Tier = 'directory'; Category = 'Users'; M365Dsc = @('AADUser'); Top = 999
            NameProperty = 'userPrincipalName'
            # -CloudUsersAndGroupsOnly: Graph rejects $filter=onPremisesSyncEnabled ne true (an advanced query) together with
            # $expand=manager, so the synced users are left out after the read, by the onPremisesSyncEnabled they hold.
            CloudOnly = @{ property = 'onPremisesSyncEnabled' }
            # Graph delta (/users/delta, $select with manager): no read per user to save, but a run can read only the users
            # that changed since the last one (Backup-MtTenant, "Incremental runs"). A changed user is read again as the
            # list reads it, with its manager.
            Delta = @{ Select = @('manager'); Incremental = $true }
            Select = @('id', 'userPrincipalName', 'displayName', 'givenName', 'surname', 'mail', 'mailNickname', 'otherMails', 'proxyAddresses', 'imAddresses', 'accountEnabled', 'userType', 'creationType', 'externalUserState', 'externalUserStateChangeDateTime', 'jobTitle', 'department', 'companyName', 'officeLocation', 'employeeId', 'employeeType', 'employeeHireDate', 'employeeOrgData', 'city', 'country', 'state', 'streetAddress', 'postalCode', 'usageLocation', 'preferredLanguage', 'preferredDataLocation', 'businessPhones', 'mobilePhone', 'faxNumber', 'assignedLicenses', 'passwordPolicies', 'passwordProfile', 'identities', 'ageGroup', 'consentProvidedForMinor', 'legalAgeGroupClassification', 'showInAddressList', 'createdDateTime', 'securityIdentifier', 'isResourceAccount', 'authorizationInfo', 'onPremisesSyncEnabled', 'onPremisesImmutableId', 'onPremisesSamAccountName', 'onPremisesDomainName', 'onPremisesDistinguishedName', 'onPremisesSecurityIdentifier', 'onPremisesUserPrincipalName', 'onPremisesExtensionAttributes', 'onPremisesProvisioningErrors')
            Expand = @('manager($select=id)'); Volatile = @('onPremisesProvisioningErrors'); Redact = @('password'); References = @('$.manager.id')
            Permissions = @('User.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/user' }
            Notes = 'The directory object only: identity, contact details, account settings and licence assignment as the user holds it (assignedLicenses). Sign-in activity, the last password change and sync times are not read. The manager is read in the same request ($expand=manager) and stored as its id. A user created again gets a new id, needs a passwordProfile, and gets licences with POST /users/{id}/assignLicense and its manager with PUT /users/{id}/manager/$ref; a user deleted in the last 30 days is restored with its id from /directory/deletedItems instead.' }
        @{ Kind = 'graph'; Service = 'entra'; Path = '/groups'; ApiVersion = 'v1.0'; Name = 'group'; DisplayName = 'Group'; Tier = 'directory'; Category = 'Groups'; M365Dsc = @('AADGroup'); Top = 999
            Select = @('id', 'displayName', 'description', 'mail', 'mailEnabled', 'mailNickname', 'securityEnabled', 'groupTypes', 'membershipRule', 'membershipRuleProcessingState', 'visibility', 'isAssignableToRole', 'classification', 'assignedLicenses', 'proxyAddresses', 'preferredDataLocation', 'preferredLanguage', 'theme', 'resourceBehaviorOptions', 'resourceProvisioningOptions', 'securityIdentifier', 'uniqueName', 'createdDateTime', 'expirationDateTime', 'renewedDateTime', 'onPremisesSyncEnabled', 'onPremisesSecurityIdentifier', 'onPremisesSamAccountName', 'onPremisesDomainName', 'onPremisesNetBiosName', 'onPremisesProvisioningErrors', 'serviceProvisioningErrors')
            # -CloudUsersAndGroupsOnly: Graph leaves out the synced groups (an advanced query), so their members and owners
            # are never read. property: a group read again for an incremental run (by id, so without the filter) is left out
            # when it is synced.
            CloudOnly = @{ filter = 'onPremisesSyncEnabled ne true'; property = 'onPremisesSyncEnabled' }
            # Graph delta: /groups/delta?$select=...,members,owners returns the members and owners of every group in one paged
            # read (members@delta, owners@delta), instead of two reads per group; the children below are read per group only
            # for a group the delta read did not return. A run can read only what changed since the last one. With
            # -CloudUsersAndGroupsOnly the delta query (which takes no such filter) gives only its link, and the children are
            # read per group the filtered list returns (Read-MtBackupType).
            Delta = @{ Select = @('members', 'owners'); Incremental = $true }
            Children = @(
                @{ Property = 'members'; Path = '/groups/{id}/members'; Select = @('id'); Ids = $true; Top = 999 }
                @{ Property = 'owners'; Path = '/groups/{id}/owners'; Select = @('id'); Ids = $true; Top = 999 }
            )
            Volatile = @('expirationDateTime', 'renewedDateTime', 'onPremisesProvisioningErrors', 'serviceProvisioningErrors'); References = @('$.members[*]', '$.owners[*]')
            Permissions = @('Group.Read.All', 'Member.Read.Hidden')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/group' }
            Notes = 'Direct members and owners, as sorted ids, read for every group at once with a delta query (GET /groups/delta with $select=...,members,owners), which also returns the service principals that GET /groups/{id}/members leaves out in v1.0; a group the delta read did not return gets GET /groups/{id}/members and /owners. A dynamic group''s members follow from its membershipRule; they are stored, not restored. Members and owners are added with POST /groups/{id}/members/$ref and /owners/$ref. A Microsoft 365 group deleted in the last 30 days is restored with its id from /directory/deletedItems. Member.Read.Hidden reads the members of groups with hidden membership.' }
        @{ Kind = 'graph'; Service = 'entra'; Path = '/servicePrincipals'; ApiVersion = 'v1.0'; Name = 'service-principal'; DisplayName = 'Service principal (enterprise app)'; Tier = 'directory'; Category = 'ServicePrincipals'; M365Dsc = @('AADServicePrincipal'); Top = 999; Redact = @('secretText', 'key')
            # Graph delta: the owners of every service principal in one paged read (owners@delta). appRoleAssignedTo is not a
            # relationship delta returns, so it is still read per service principal. Not incremental: the list reads the
            # whole object, and a delta query without $select tracks only some of its properties.
            Delta = @{ Select = @('owners') }
            Children = @(
                @{ Property = 'owners'; Path = '/servicePrincipals/{id}/owners'; Select = @('id'); Ids = $true; Top = 999 }
                @{ Property = 'appRoleAssignedTo'; Path = '/servicePrincipals/{id}/appRoleAssignedTo'; Top = 999 }
            )
            References = @('$.owners[*]', '$.appRoleAssignedTo[*].principalId', '$.appRoleAssignedTo[*].resourceId')
            Permissions = @('Application.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/serviceprincipal' }
            Notes = 'Owners are read for every service principal at once (GET /servicePrincipals/delta?$select=owners), the app role assignments one service principal at a time. Every service principal, Microsoft''s own included (their appRoleAssignmentRequired, accountEnabled and assignments are tenant configuration). The app role assignments are stored on the resource that grants them (appRoleAssignedTo: the users, groups and apps given its roles, application permissions included), never on the principal. A service principal is created again for its appId with POST /servicePrincipals; assignments with POST /servicePrincipals/{id}/appRoleAssignedTo.' }
        @{ Kind = 'graph'; Service = 'entra'; Path = '/applications'; ApiVersion = 'v1.0'; Group = 'graph:applications#directory'; EntraExporter = $true; Maester = $true; Name = 'application'; DisplayName = 'App registration'; Tier = 'directory'; Category = 'Applications'; M365Dsc = @('AADApplication'); Top = 999; Redact = @('secretText', 'key')
            # Graph delta: the owners of every app registration in one paged read (owners@delta). Not incremental, as for
            # service principals.
            Delta = @{ Select = @('owners') }
            Children = @(@{ Property = 'owners'; Path = '/applications/{id}/owners'; Select = @('id'); Ids = $true; Top = 999 })
            References = @('$.owners[*]')
            Permissions = @('Application.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/application' }
            Notes = 'Every app registration, with its owners as sorted ids (read for every app at once, GET /applications/delta?$select=owners). Graph never returns a client secret, so a restored app gets new ones (POST /applications/{id}/addPassword). An app deleted in the last 30 days is restored with its id from /directory/deletedItems. entra/application-federated-identity-credential keeps the federated credentials.' }
        @{ Kind = 'graph'; Service = 'entra'; Path = '/devices'; ApiVersion = 'v1.0'; Name = 'device'; DisplayName = 'Device'; Tier = 'directory'; Category = 'Devices'; Top = 999
            Select = @('id', 'deviceId', 'displayName', 'accountEnabled', 'operatingSystem', 'operatingSystemVersion', 'trustType', 'profileType', 'deviceOwnership', 'enrollmentType', 'enrollmentProfileName', 'isCompliant', 'isManaged', 'complianceExpirationDateTime', 'manufacturer', 'model', 'mdmAppId', 'physicalIds', 'systemLabels', 'deviceCategory', 'extensionAttributes', 'registrationDateTime', 'createdDateTime', 'onPremisesSyncEnabled', 'onPremisesSecurityIdentifier')
            Expand = @('registeredOwners($select=id)')
            Volatile = @('operatingSystemVersion', 'isCompliant', 'isManaged', 'complianceExpirationDateTime')
            References = @('$.registeredOwners[*].id')
            Permissions = @('Device.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/device'; create = $null }
            Notes = 'The Entra device objects (not Intune''s managed devices), with their registered owners read in the same request ($expand=registeredOwners, which Graph caps at 20 per device). Sign-in times and sync times are not read; the OS version and compliance state are stored but left out of the content hash. A device registers itself, so a restore only patches accountEnabled and extensionAttributes.' }
        @{ Kind = 'graph'; Zta = $true; Service = 'entra'; Path = '/oauth2PermissionGrants'; ApiVersion = 'v1.0'; Name = 'oauth2-permission-grant'; DisplayName = 'Delegated permission grant (OAuth2 consent)'; Tier = 'directory'; Category = 'PermissionGrants'; Top = 999
            NameProperty = 'clientId'; References = @('$.clientId', '$.resourceId', '$.principalId')
            Permissions = @('DelegatedPermissionGrant.Read.All')
            Restore = @{ docs = 'https://learn.microsoft.com/graph/api/resources/oauth2permissiongrant' }
            Notes = 'Every delegated permission consent: for all users (consentType AllPrincipals) and for one user (Principal), which can be many in a tenant that lets users consent.' }

        # Power Platform admin API (Connect-Maester -Service Azure). Needs the Power Platform administrator role.
        @{ Kind = 'rest'; Maester = $true; M365Dsc = @('PPTenantSettings'); Service = 'power-platform'; Endpoint = 'powerPlatform'; Path = '/providers/Microsoft.BusinessAppPlatform/listTenantSettings'
            Query = @{ 'api-version' = '2023-06-01' }; Method = 'POST'; Name = 'tenant-settings'; DisplayName = 'Power Platform tenant settings'; Singleton = $true; Enabled = $true
            Notes = 'The tenant-wide switches: who can create environments and trials, sharing limits, Copilot and AI features, guest access.' }
        @{ Kind = 'rest'; Maester = $true; M365Dsc = @('PPPowerAppsEnvironment'); Service = 'power-platform'; Endpoint = 'powerPlatform'; Path = '/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments'
            Query = @{ 'api-version' = '2023-06-01'; '$expand' = 'properties.governanceConfiguration' }; Name = 'environment'; DisplayName = 'Power Platform environment'; Key = 'name'; NameProperty = 'properties.displayName'; Enabled = $true
            Volatile = @('properties.lastModifiedTime', 'properties.lastActivity', 'properties.states')
            Notes = 'Each environment with its type, region, security group, Dataverse link and managed-environment governance (sharing limits, solution checker, usage insights).' }

        # Microsoft Fabric admin API (Connect-Maester -Service Azure). Needs the Fabric administrator role.
        @{ Kind = 'rest'; Learn = $true; Service = 'fabric'; Endpoint = 'fabric'; Path = '/v1/admin/capacities/delegatedTenantSettingOverrides'; Name = 'capacity-setting-override'; DisplayName = 'Capacity tenant setting override'; Enabled = $true
            Notes = 'The tenant settings a capacity admin overrode, per capacity (id).' }
        @{ Kind = 'rest'; Learn = $true; Service = 'fabric'; Endpoint = 'fabric'; Path = '/v1/admin/domains/delegatedTenantSettingOverrides'; Name = 'domain-setting-override'; DisplayName = 'Domain tenant setting override'; Enabled = $true
            Notes = 'The tenant settings a domain admin overrode, per domain (id).' }
        @{ Kind = 'rest'; Learn = $true; Service = 'fabric'; Endpoint = 'fabric'; Path = '/v1/admin/workspaces/delegatedTenantSettingOverrides'; Name = 'workspace-setting-override'; DisplayName = 'Workspace tenant setting override'; Enabled = $true
            Notes = 'The tenant settings a workspace admin overrode, per workspace (id).' }
        @{ Kind = 'rest'; Learn = $true; Service = 'fabric'; Endpoint = 'fabric'; Path = '/v1/admin/domains'; List = 'domains'; Name = 'domain'; DisplayName = 'Domain'; NameProperty = 'displayName'; Enabled = $true
            Children = @(@{ Property = 'roleAssignments'; Path = '/v1/admin/domains/{id}/roleAssignments' })
            Notes = 'Domains and subdomains (parentDomainId), their default sensitivity label, and their admins and contributors.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'fabric'; Endpoint = 'fabric'; Path = '/v1/admin/tags'; Name = 'tag'; DisplayName = 'Tag'; NameProperty = 'displayName'; Enabled = $true }
        @{ Kind = 'rest'; Learn = $true; Service = 'fabric'; Endpoint = 'fabric'; Path = '/v1/admin/items/externalDataShares'; Name = 'external-data-share'; DisplayName = 'External data share'; NameProperty = 'id'; Enabled = $true
            Notes = 'Data shared with users in other tenants, by item and recipient.' }

        # Azure Resource Manager (Connect-Maester -Service Azure): the governance layer above the resources, at each
        # management group and subscription the connection sees. The resources themselves are not read.
        @{ Kind = 'rest'; Maester = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/providers/Microsoft.Management/managementGroups'; Query = @{ 'api-version' = '2021-04-01' }
            Name = 'management-group'; DisplayName = 'Management group'; NameProperty = 'properties.displayName'; Enabled = $true
            Children = @(@{ Property = 'details'; Path = '{id}'; Single = $true; Query = @{ 'api-version' = '2021-04-01'; '$expand' = 'children' } })
            Notes = 'Each management group with its parent and children (details), which make the tree. Needs Reader on the management groups (the root one for all of them).' }
        @{ Kind = 'rest'; M365Dsc = @('AzureSubscription'); Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/subscriptions'; Query = @{ 'api-version' = '2022-12-01' }
            Name = 'subscription'; DisplayName = 'Subscription'; NameProperty = 'displayName'; Enabled = $true
            Notes = 'The subscriptions the connection sees, with their state, tags and spending limit.' }
        @{ Kind = 'rest'; Maester = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/providers/Microsoft.Subscription/policies/default'; Query = @{ 'api-version' = '2021-10-01' }
            Name = 'subscription-policy'; DisplayName = 'Subscription policy'; Singleton = $true; Enabled = $true
            Notes = 'Whether subscriptions may move into or out of the tenant, and who is exempt.' }
        @{ Kind = 'rest'; Maester = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/roleAssignments'; Scope = @('managementGroup', 'subscription')
            Query = @{ 'api-version' = '2022-04-01'; '$filter' = 'atScope()' }; Name = 'role-assignment'; DisplayName = 'Role assignment'; Enabled = $true
            Notes = 'Azure RBAC assignments at each management group and subscription (atScope(): those made there and above, each kept once). Assignments on resource groups and resources are not read.' }
        @{ Kind = 'rest'; Maester = $true; M365Dsc = @('AzureRoleDefinition'); Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/roleDefinitions'; Scope = @('managementGroup', 'subscription')
            Query = @{ 'api-version' = '2022-04-01'; '$filter' = "type eq 'CustomRole'" }; Name = 'role-definition'; DisplayName = 'Custom role definition'; NameProperty = 'properties.roleName'; Enabled = $true
            Notes = 'Custom roles only; built-in roles are the same in every tenant.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/policyAssignments'; Scope = @('managementGroup', 'subscription')
            Query = @{ 'api-version' = '2023-04-01'; '$filter' = 'atExactScope()' }; Name = 'policy-assignment'; DisplayName = 'Policy assignment'; NameProperty = 'properties.displayName'; Enabled = $true
            Notes = 'Azure Policy and initiative assignments made at each management group and subscription, with their parameters, exclusions and enforcement mode.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/policyDefinitions'; Scope = @('managementGroup', 'subscription')
            Query = @{ 'api-version' = '2023-04-01'; '$filter' = "policyType eq 'Custom'" }; Name = 'policy-definition'; DisplayName = 'Custom policy definition'; NameProperty = 'properties.displayName'; Enabled = $true
            Notes = 'Custom policy definitions only; the built-in ones (thousands) are the same in every tenant.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/policySetDefinitions'; Scope = @('managementGroup', 'subscription')
            Query = @{ 'api-version' = '2023-04-01'; '$filter' = "policyType eq 'Custom'" }; Name = 'policy-set-definition'; DisplayName = 'Custom initiative definition'; NameProperty = 'properties.displayName'; Enabled = $true
            Notes = 'Custom initiatives (policy set definitions) only.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/policyExemptions'; Scope = @('managementGroup', 'subscription')
            Query = @{ 'api-version' = '2022-07-01-preview'; '$filter' = 'atExactScope()' }; Name = 'policy-exemption'; DisplayName = 'Policy exemption'; NameProperty = 'properties.displayName'; Enabled = $true
            Notes = 'Exemptions from policy assignments made at each management group and subscription, with their category and expiry.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Security/pricings'; Scope = @('subscription')
            Query = @{ 'api-version' = '2024-01-01' }; Name = 'defender-plan'; DisplayName = 'Defender for Cloud plan'; Enabled = $true; Volatile = @('properties.freeTrialRemainingTime')
            Notes = 'Which Defender for Cloud plans are on in each subscription, with their sub-plan and extensions.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Security/securityContacts'; Scope = @('subscription')
            Query = @{ 'api-version' = '2023-12-01-preview' }; Name = 'security-contact'; DisplayName = 'Defender for Cloud security contact'; Enabled = $true
            Notes = 'Who Defender for Cloud emails about alerts and attack paths in each subscription.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Insights/diagnosticSettings'; Scope = @('subscription')
            Query = @{ 'api-version' = '2021-05-01-preview' }; Name = 'activity-log-diagnostic-setting'; DisplayName = 'Activity log diagnostic setting'; Enabled = $true
            Notes = 'Where each subscription sends its activity log.' }
        @{ Kind = 'rest'; Learn = $true; Service = 'azure'; Endpoint = 'azureResourceManager'; Path = '/{scope}/providers/Microsoft.Authorization/locks'; Scope = @('subscription')
            Query = @{ 'api-version' = '2020-05-01' }; Name = 'resource-lock'; DisplayName = 'Resource lock'; Enabled = $true
            Notes = 'The delete and read-only locks in each subscription, on the subscription, its resource groups and resources.' }
    )

    # Top-level Graph paths EntraExporter (MIT) exports, from src/Get-EEDefaultSchema.ps1.
    EntraExporterPaths        = @(
        '/AdministrativeUnits'
        '/admin/sharepoint/settings'
        '/applications'
        '/devices'
        '/directory/onPremisesSynchronization'
        '/directoryRoles'
        '/domains'
        '/groupSettings'
        '/groups'
        '/identity/apiConnectors'
        '/identity/b2cUserFlows'
        '/identity/b2xUserFlows'
        '/identity/conditionalAccess/authenticationContextClassReferences'
        '/identity/conditionalAccess/namedLocations'
        '/identity/conditionalAccess/policies'
        '/identity/customAuthenticationExtensions'
        '/identity/userFlowAttributes'
        '/identity/userFlows'
        '/identityGovernance/accessReviews/definitions'
        '/identityGovernance/entitlementManagement/accessPackages'
        '/identityGovernance/entitlementManagement/connectedOrganizations'
        '/identityGovernance/entitlementManagement/settings'
        '/identityGovernance/termsOfUse/agreements'
        '/agreements'
        '/identityProviders'
        '/onPremisesPublishingProfiles/applicationProxy/connectorGroups'
        '/onPremisesPublishingProfiles/applicationProxy/connectors'
        '/onPremisesPublishingProfiles/provisioning'
        '/organization'
        '/policies/activityBasedTimeoutPolicies'
        '/policies/adminConsentRequestPolicy'
        '/policies/appManagementPolicies'
        '/policies/authorizationPolicy'
        '/policies/claimsMappingPolicies'
        '/policies/crossTenantAccessPolicy'
        '/policies/crossTenantAccessPolicy/default'
        '/policies/crossTenantAccessPolicy/partners'
        '/policies/defaultAppManagementPolicy'
        '/policies/externalIdentitiesPolicy'
        '/policies/featureRolloutPolicies'
        '/policies/homeRealmDiscoveryPolicies'
        '/policies/identitySecurityDefaultsEnforcementPolicy'
        '/policies/permissionGrantPolicies'
        '/policies/tokenIssuancePolicies'
        '/policies/tokenLifetimePolicies'
        '/roleManagement/cloudPC/roleAssignments'
        '/roleManagement/cloudPC/roleDefinitions'
        '/roleManagement/deviceManagement/roleAssignments'
        '/roleManagement/deviceManagement/roleDefinitions'
        '/roleManagement/directory/roleAssignments'
        '/roleManagement/directory/roleDefinitions'
        '/roleManagement/entitlementManagement/roleAssignments'
        '/roleManagement/entitlementManagement/roleDefinitions'
        '/roleManagement/exchange/roleAssignments'
        '/roleManagement/exchange/roleDefinitions'
        '/servicePrincipals'
        '/subscribedSkus'
        '/teamwork'
        '/users'
    )

    # Graph paths CIPP reads that match a catalogue path.
    CippPaths                 = @(
        '/admin/entra/uxSetting'
        '/admin/forms/settings'
        '/admin/people/namePronunciation'
        '/admin/people/photoUpdateSettings'
        '/admin/people/pronouns'
        '/admin/reportSettings'
        '/admin/sharepoint/settings'
        '/applications'
        '/copilot/admin/catalog/packages'
        '/copilot/admin/policySettings'
        '/copilot/admin/settings/limitedMode'
        '/deviceAppManagement/androidManagedAppProtections'
        '/deviceAppManagement/iosManagedAppProtections'
        '/deviceAppManagement/mobileAppConfigurations'
        '/deviceAppManagement/mobileApps'
        '/deviceAppManagement/targetedManagedAppConfigurations'
        '/deviceManagement/androidDeviceOwnerEnrollmentProfiles'
        '/deviceManagement/applePushNotificationCertificate'
        '/deviceManagement/appleUserInitiatedEnrollmentProfiles'
        '/deviceManagement/assignmentFilters'
        '/deviceManagement/configurationPolicies'
        '/deviceManagement/dataProcessorServiceForWindowsFeaturesOnboarding'
        '/deviceManagement/deviceCompliancePolicies'
        '/deviceManagement/deviceConfigurations'
        '/deviceManagement/deviceEnrollmentConfigurations'
        '/deviceManagement/deviceHealthScripts'
        '/deviceManagement/deviceManagementScripts'
        '/deviceManagement/deviceShellScripts'
        '/deviceManagement/groupPolicyConfigurations'
        '/deviceManagement/hardwareConfigurations'
        '/deviceManagement/intuneBrandingProfiles'
        '/deviceManagement/managedDeviceCleanupRules'
        '/deviceManagement/mobileThreatDefenseConnectors'
        '/deviceManagement/reusablePolicySettings'
        '/deviceManagement/settings'
        '/deviceManagement/windowsAutopilotDeploymentProfiles'
        '/deviceManagement/windowsDriverUpdateProfiles'
        '/deviceManagement/windowsFeatureUpdateProfiles'
        '/deviceManagement/windowsQualityUpdatePolicies'
        '/deviceManagement/windowsQualityUpdateProfiles'
        '/directory/administrativeUnits'
        '/directory/recommendationConfiguration'
        '/domains'
        '/identity/conditionalAccess/authenticationContextClassReferences'
        '/identity/conditionalAccess/namedLocations'
        '/identity/conditionalAccess/policies'
        '/networkAccess/connectivity/remoteNetworks'
        '/networkAccess/filteringPolicies'
        '/networkAccess/filteringProfiles'
        '/networkAccess/forwardingProfiles'
        '/networkAccess/settings/conditionalAccess'
        '/networkAccess/settings/customBlockPage'
        '/organization'
        '/policies/activityBasedTimeoutPolicies'
        '/policies/adminConsentRequestPolicy'
        '/policies/appManagementPolicies'
        '/policies/authenticationFlowsPolicy'
        '/policies/authenticationMethodsPolicy'
        '/policies/authenticationMethodsPolicy/authenticationMethodConfigurations'
        '/policies/authorizationPolicy'
        '/policies/b2bManagementPolicies'
        '/policies/crossTenantAccessPolicy'
        '/policies/crossTenantAccessPolicy/default'
        '/policies/crossTenantAccessPolicy/default/m365Capabilities'
        '/policies/crossTenantAccessPolicy/partners'
        '/policies/defaultAppManagementPolicy'
        '/policies/deviceRegistrationPolicy'
        '/policies/homeRealmDiscoveryPolicies'
        '/policies/identitySecurityDefaultsEnforcementPolicy'
        '/policies/mfaServicePolicy'
        '/policies/mobileDeviceManagementPolicies'
        '/policies/permissionGrantPolicies'
        '/policies/roleManagementPolicies'
        '/roleManagement/directory/roleEligibilitySchedules'
        '/roleManagement/exchange/roleDefinitions'
        '/settings'
    )
}
