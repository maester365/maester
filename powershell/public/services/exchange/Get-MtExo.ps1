function Get-MtExo {
    <#
    .SYNOPSIS
    Retrieves cached response or requests from cmdlet

    .DESCRIPTION
    Manages the EXO cmdlet caching.

    When Set-MtServiceToken has given Maester a token for the service, the cmdlet runs over the service's
    admin REST API with no PowerShell module (Invoke-MtServiceCommand). Otherwise, or when the REST call fails
    and the module is connected, it runs through the ExchangeOnlineManagement module.

    AdminAuditLogConfig requires Exchange Online. Without REST or a connected Exchange Online module
    exporting Get-AdminAuditLogConfig, it throws MtExoAuditCommandUnavailable. If REST failed and no such
    module can answer, it throws the original REST error.

    .PARAMETER Request
    Provide the name of the EXO Cmdlet without the Get- prepended (e.g. Get-AcceptedDomain = -Request AcceptedDomain)

    .EXAMPLE
    Get-MtExo -Request AcceptedDomain

    Returns accepted domains for a tenant

    .LINK
    https://maester.dev/docs/commands/Get-MtExo
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingInvokeExpression", "")]
    [CmdletBinding()]
    [OutputType([string], [object[]], [psobject])]
    param(
        [string] $Request = ($MyInvocation.InvocationName).Substring(6)
    )
    <#
    $policies = @{
        "SafeAttachmentPolicy"      = Get-SafeAttachmentPolicy #RecommendedPolicyType -eq "Standard", "Strict"
        "ATPBuiltInProtectionRule"  = Get-ATPBuiltInProtectionRule
        "EOPProtectionPolicyRule"   = Get-EOPProtectionPolicyRule #-Identity "*Preset Security Policy" #IsBuiltInProtection
        "ATPProtectionPolicyRule"   = Get-ATPProtectionPolicyRule #-Identity "*Preset Security Policy" #IsBuiltInProtection
    }
    #>

    ### To add new commands
    ### - add them to the hashtable below
    ### - confirm the command's return type is in OutputType (e.g. (Get-AcceptedDomain).GetType().Name)
    $commands = @{
        "AcceptedDomain"                 = "Get-AcceptedDomain -ResultSize 'Unlimited'"
        "RemoteDomain"                   = "Get-RemoteDomain"
        "TransportConfig"                = "Get-TransportConfig"
        "TransportRule"                  = "Get-TransportRule"
        "OrganizationConfig"             = "Get-OrganizationConfig"
        "DkimSigningConfig"              = "Get-DkimSigningConfig"
        "SharingPolicy"                  = "Get-SharingPolicy"
        "DlpComplianceRule"              = "Get-DlpComplianceRule"
        "DlpCompliancePolicy"            = "Get-DlpCompliancePolicy"
        "RetentionCompliancePolicy"      = "Get-RetentionCompliancePolicy"
        "AppRetentionCompliancePolicy"   = "Get-AppRetentionCompliancePolicy"
        "MalwareFilterPolicy"            = "Get-MalwareFilterPolicy"
        "HostedContentFilterPolicy"      = "Get-HostedContentFilterPolicy"
        "HostedConnectionFilterPolicy"   = "Get-HostedConnectionFilterPolicy"
        "AntiPhishPolicy"                = "Get-AntiPhishPolicy"
        "SafeAttachmentPolicy"           = "Get-SafeAttachmentPolicy"
        "SafeLinksPolicy"                = "Get-SafeLinksPolicy"
        "HostedOutboundSpamFilterPolicy" = "Get-HostedOutboundSpamFilterPolicy"
        "AtpPolicyForO365"               = "Get-AtpPolicyForO365"
        "ATPBuiltInProtectionRule"       = "Get-ATPBuiltInProtectionRule"
        "EOPProtectionPolicyRule"        = "Get-EOPProtectionPolicyRule"
        "ATPProtectionPolicyRule"        = "Get-ATPProtectionPolicyRule"
        "ProtectionAlert"                = "Get-ProtectionAlert"
        "TeamsProtectionPolicy"          = "Get-TeamsProtectionPolicy"
        "TeamsProtectionPolicyRule"      = "Get-TeamsProtectionPolicyRule"
        "ReportSubmissionPolicy"         = "Get-ReportSubmissionPolicy"
        "EXOMailbox"                     = "Get-EXOMailbox -ResultSize 'Unlimited'"
        "EXOSharedMailbox"               = "Get-EXOMailbox -RecipientTypeDetails 'SharedMailbox' -ResultSize 'Unlimited'"
        "ArcConfig"                      = "Get-ArcConfig"
        "ExternalInOutlook"              = "Get-ExternalInOutlook"
        "InboundConnector"               = "Get-InboundConnector"
        "SafeLinksRule"                  = "Get-SafeLinksRule"
        "SafeAttachmentRule"             = "Get-SafeAttachmentRule"
        "MalwareFilterRule"              = "Get-MalwareFilterRule"
        "AntiPhishRule"                  = "Get-AntiPhishRule"
        "QuarantinePolicy"               = "Get-QuarantinePolicy"
        "QuarantinePolicyGlobal"         = "Get-QuarantinePolicy -QuarantinePolicyType 'GlobalQuarantinePolicy'"
        "HostedOutboundSpamFilterRule"   = "Get-HostedOutboundSpamFilterRule"
        "HostedContentFilterRule"        = "Get-HostedContentFilterRule"
        "OwaMailboxPolicy"               = "Get-OwaMailboxPolicy"
        "RoleAssignmentPolicy"           = "Get-RoleAssignmentPolicy"
        "ManagementRoleAssignment"       = "Get-ManagementRoleAssignment"
        "ConnectionInformation"          = "Get-ConnectionInformation"
        "AdminAuditLogConfig"            = "Get-AdminAuditLogConfig"
        "UnifiedAuditLogRetentionPolicy" = "Get-UnifiedAuditLogRetentionPolicy"
        "EXOMailboxAudit"                = "Get-EXOMailbox -RecipientTypeDetails 'UserMailbox' -PropertySets 'Audit','Minimum' -ResultSize 'Unlimited'"
        "MailboxAuditBypassAssociation"  = "Get-MailboxAuditBypassAssociation -ResultSize 'Unlimited' -WarningAction 'SilentlyContinue'"
        "EmailTenantSettings"            = "Get-EmailTenantSettings"
        "VipUser"                        = "Get-User -IsVIP -ResultSize 'Unlimited'"
        "LabelPolicy"                    = "Get-LabelPolicy -WarningAction 'SilentlyContinue'"
        "Label"                          = "Get-Label"
        "EXOMailboxRoleAssignmentPolicy" = "Get-EXOMailbox -RecipientTypeDetails 'UserMailbox' -Properties 'RoleAssignmentPolicy' -ResultSize 'Unlimited'"
    }


    # The same reads over REST (Invoke-MtServiceCommand). Service is where the cmdlet lives; the module's
    # Get-EXOMailbox has no REST command of the same name, so Get-Mailbox stands in for it. A request that is
    # not listed (ConnectionInformation) is about the module itself and always runs through it.
    $restCommands = @{
        "AcceptedDomain"                 = @{ Command = 'Get-AcceptedDomain'; Parameters = @{ ResultSize = 'Unlimited' } }
        "RemoteDomain"                   = @{ Command = 'Get-RemoteDomain' }
        "TransportConfig"                = @{ Command = 'Get-TransportConfig' }
        "TransportRule"                  = @{ Command = 'Get-TransportRule' }
        "OrganizationConfig"             = @{ Command = 'Get-OrganizationConfig' }
        "DkimSigningConfig"              = @{ Command = 'Get-DkimSigningConfig' }
        "SharingPolicy"                  = @{ Command = 'Get-SharingPolicy' }
        "DlpComplianceRule"              = @{ Command = 'Get-DlpComplianceRule'; Service = 'SecurityCompliance' }
        "DlpCompliancePolicy"            = @{ Command = 'Get-DlpCompliancePolicy'; Service = 'SecurityCompliance' }
        "RetentionCompliancePolicy"      = @{ Command = 'Get-RetentionCompliancePolicy'; Service = 'SecurityCompliance' }
        "AppRetentionCompliancePolicy"   = @{ Command = 'Get-AppRetentionCompliancePolicy'; Service = 'SecurityCompliance' }
        "MalwareFilterPolicy"            = @{ Command = 'Get-MalwareFilterPolicy' }
        "HostedContentFilterPolicy"      = @{ Command = 'Get-HostedContentFilterPolicy' }
        "HostedConnectionFilterPolicy"   = @{ Command = 'Get-HostedConnectionFilterPolicy' }
        "AntiPhishPolicy"                = @{ Command = 'Get-AntiPhishPolicy' }
        "SafeAttachmentPolicy"           = @{ Command = 'Get-SafeAttachmentPolicy' }
        "SafeLinksPolicy"                = @{ Command = 'Get-SafeLinksPolicy' }
        "HostedOutboundSpamFilterPolicy" = @{ Command = 'Get-HostedOutboundSpamFilterPolicy' }
        "AtpPolicyForO365"               = @{ Command = 'Get-AtpPolicyForO365' }
        "ATPBuiltInProtectionRule"       = @{ Command = 'Get-ATPBuiltInProtectionRule' }
        "EOPProtectionPolicyRule"        = @{ Command = 'Get-EOPProtectionPolicyRule' }
        "ATPProtectionPolicyRule"        = @{ Command = 'Get-ATPProtectionPolicyRule' }
        "ProtectionAlert"                = @{ Command = 'Get-ProtectionAlert'; Service = 'SecurityCompliance' }
        "TeamsProtectionPolicy"          = @{ Command = 'Get-TeamsProtectionPolicy' }
        "TeamsProtectionPolicyRule"      = @{ Command = 'Get-TeamsProtectionPolicyRule' }
        "ReportSubmissionPolicy"         = @{ Command = 'Get-ReportSubmissionPolicy' }
        "EXOMailbox"                     = @{ Command = 'Get-Mailbox'; Parameters = @{ ResultSize = 'Unlimited' } }
        "EXOSharedMailbox"               = @{ Command = 'Get-Mailbox'; Parameters = @{ RecipientTypeDetails = 'SharedMailbox'; ResultSize = 'Unlimited' } }
        "ArcConfig"                      = @{ Command = 'Get-ArcConfig' }
        "ExternalInOutlook"              = @{ Command = 'Get-ExternalInOutlook' }
        "InboundConnector"               = @{ Command = 'Get-InboundConnector' }
        "SafeLinksRule"                  = @{ Command = 'Get-SafeLinksRule' }
        "SafeAttachmentRule"             = @{ Command = 'Get-SafeAttachmentRule' }
        "MalwareFilterRule"              = @{ Command = 'Get-MalwareFilterRule' }
        "AntiPhishRule"                  = @{ Command = 'Get-AntiPhishRule' }
        "QuarantinePolicy"               = @{ Command = 'Get-QuarantinePolicy' }
        "QuarantinePolicyGlobal"         = @{ Command = 'Get-QuarantinePolicy'; Parameters = @{ QuarantinePolicyType = 'GlobalQuarantinePolicy' } }
        "HostedOutboundSpamFilterRule"   = @{ Command = 'Get-HostedOutboundSpamFilterRule' }
        "HostedContentFilterRule"        = @{ Command = 'Get-HostedContentFilterRule' }
        "OwaMailboxPolicy"               = @{ Command = 'Get-OwaMailboxPolicy' }
        "RoleAssignmentPolicy"           = @{ Command = 'Get-RoleAssignmentPolicy' }
        "ManagementRoleAssignment"       = @{ Command = 'Get-ManagementRoleAssignment' }
        # Always Exchange Online's copy: the Security & Compliance one reports ingestion as off (#1802).
        "AdminAuditLogConfig"            = @{ Command = 'Get-AdminAuditLogConfig' }
        "UnifiedAuditLogRetentionPolicy" = @{ Command = 'Get-UnifiedAuditLogRetentionPolicy'; Service = 'SecurityCompliance' }
        "EXOMailboxAudit"                = @{ Command = 'Get-Mailbox'; Parameters = @{ RecipientTypeDetails = 'UserMailbox'; ResultSize = 'Unlimited' } }
        "MailboxAuditBypassAssociation"  = @{ Command = 'Get-MailboxAuditBypassAssociation'; Parameters = @{ ResultSize = 'Unlimited' } }
        "EmailTenantSettings"            = @{ Command = 'Get-EmailTenantSettings' }
        "VipUser"                        = @{ Command = 'Get-User'; Parameters = @{ IsVIP = $true; ResultSize = 'Unlimited' } }
        "LabelPolicy"                    = @{ Command = 'Get-LabelPolicy'; Service = 'SecurityCompliance' }
        "Label"                          = @{ Command = 'Get-Label'; Service = 'SecurityCompliance' }
        "EXOMailboxRoleAssignmentPolicy" = @{ Command = 'Get-Mailbox'; Parameters = @{ RecipientTypeDetails = 'UserMailbox'; ResultSize = 'Unlimited' } }
    }

    if ($Request -eq "Exo") {
        Write-Error "$($MyInvocation.InvocationName) called with invalid -Request, specify value (e.g., AcceptedDomain)"
        return "Unable to obtain policy"
    }
    elseif ($Request -notin $commands.Keys) {
        Write-Error "$($MyInvocation.InvocationName) called with unsupported -Request"
        return "Unable to obtain policy"
    }

    if ($null -eq $__MtSession.ExoCache.$Request) {
        Write-Verbose "$request not in cache, requesting."
        $auditRequest = $Request -eq 'AdminAuditLogConfig'
        $auditRestError = $null
        $restCommand = $restCommands[$Request]
        if ($restCommand) {
            $restService = if ($restCommand.Service) { $restCommand.Service } else { 'ExchangeOnline' }
            $moduleCommand = ($commands.$Request -split '\s', 2)[0]
            try {
                if (Test-MtServiceRestUsable -Service $restService -ModuleCommand $moduleCommand -DeferModuleFallback:$auditRequest) {
                    $restParameters = if ($restCommand.Parameters) { $restCommand.Parameters } else { @{} }
                    $response = Invoke-MtServiceCommand -Service $restService -Command $restCommand.Command -Parameters $restParameters
                    $__MtSession.ExoCache.$Request = $response
                    return $response
                }
            } catch {
                if ($auditRequest) {
                    $auditRestError = $_
                } else {
                    # The module, when it is connected, can still answer: the REST API is not documented and can change.
                    if (-not (Get-Command -Name $moduleCommand -ListImported -ErrorAction SilentlyContinue)) { throw }
                    Write-Warning "$($restCommand.Command) failed over REST, so Maester read it through the Exchange Online module. $($_.Exception.Message)"
                }
            }
        }
        if ($Request -eq "VipUser") {
            $exoModule = Get-MtExo -Request ConnectionInformation |
                Where-Object { $_.IsEopSession -ne $true -and $_.State -eq 'Connected' } |
                Where-Object {
                    $candidateModuleName = Split-Path -Path $_.ModuleName -Leaf
                    $candidateModule = Get-Module -Name $candidateModuleName
                    $candidateModule -and
                    $candidateModule.ExportedCommands.ContainsKey('Get-User') -and
                    $candidateModule.ExportedCommands['Get-User'].Parameters.ContainsKey('IsVIP')
                } |
                Select-Object -First 1 -ExpandProperty ModuleName
            if (-not $exoModule) {
                throw 'Get-User -IsVIP is not available. Connect to Exchange Online with Connect-ExchangeOnline.'
            }
            $exoModuleName = Split-Path -Path $exoModule -Leaf
            $commands.$Request = "$exoModuleName\Get-User -IsVIP -ResultSize 'Unlimited'"
        }
        elseif ($auditRequest) {
            # Connect-IPPSSession also exports Get-AdminAuditLogConfig, and its copy reports
            # UnifiedAuditLogIngestionEnabled as False (#1802). Never run the unqualified command.
            $auditCommand = $null
            $incomplete = $false
            if (Get-Command -Name Get-ConnectionInformation -ListImported -ErrorAction SilentlyContinue) {
                try {
                    $connections = Get-MtExo -Request ConnectionInformation
                } catch {
                    if ($auditRestError) { throw $auditRestError }
                    throw
                }
                foreach ($connection in $connections) {
                    if ($connection.State -ne 'Connected' -or $connection.IsEopSession -eq $true) { continue }
                    if ($connection.IsEopSession -isnot [bool] -or -not $connection.ModuleName) {
                        $incomplete = $true
                        continue
                    }
                    $moduleName = Split-Path -Path $connection.ModuleName -Leaf
                    $module = Get-Module -Name $moduleName
                    if ($module -and $module.ExportedCommands.ContainsKey('Get-AdminAuditLogConfig')) {
                        $auditCommand = $module.ExportedCommands['Get-AdminAuditLogConfig']
                        break
                    }
                }
            }
            if (-not $auditCommand) {
                if ($auditRestError) { throw $auditRestError }
                if ($incomplete) { throw 'Incomplete connection information for Get-AdminAuditLogConfig.' }
                $exception = [System.InvalidOperationException]::new('No connected Exchange Online module exports Get-AdminAuditLogConfig.')
                throw [System.Management.Automation.ErrorRecord]::new($exception, 'MtExoAuditCommandUnavailable', 'ResourceUnavailable', $Request)
            }
        }
        $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
        $answered = $false
        try {
            if ($auditRequest) {
                $response = & $auditCommand -ErrorAction Stop
                if ($auditRestError) {
                    Write-Warning "Maester read Get-AdminAuditLogConfig through the Exchange Online module after REST failed. $($auditRestError.Exception.Message)"
                }
            } else {
                $response = Invoke-Expression $commands.$Request -ErrorAction Stop
            }
            $answered = $true
        } finally {
            if ($requestClock) { Send-MtRunRequestEvent -Service Exchange -Method PS -Path (($commands.$Request -split '\s', 2)[0] -replace '^.*\\') -Failed:(-not $answered) -Clock $requestClock }
        }
        $__MtSession.ExoCache.$Request = $response
    }
    else {
        Write-Verbose "$request in cache."
        if ($__MtSession.RunEvents) { Send-MtRunRequestEvent -Service Exchange -Method PS -Path (($commands.$Request -split '\s', 2)[0]) -FromCache }
        $response = $__MtSession.ExoCache.$Request
    }

    return $response
}
