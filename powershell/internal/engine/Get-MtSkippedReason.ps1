function Get-MtSkippedReason {
    <#
    .SYNOPSIS
    Returns the description for why a test was skipped.
    #>
    param(
        # The reason for skipping
        [string] $SkippedBecause
    )

    switch ($SkippedBecause) {
        "NotConnectedAzure" { "Not connected to Azure. See [Connecting to Azure](https://maester.dev/docs/connect-maester/#connect-to-azure-exchange-online-and-teams)"; break }
        "NotConnectedExchange" { "Not connected to Exchange Online. See [Connecting to Exchange Online](https://maester.dev/docs/connect-maester/#connect-to-azure-exchange-online-and-teams)"; break }
        "NotConnectedSecurityCompliance" { "Not connected to Security & Compliance. See [Connecting to Security & Compliance](https://maester.dev/docs/connect-maester/#connect-to-azure-exchange-online-and-teams)"; break }
        "NotConnectedTeams" { "Not connected to Teams. See [Connecting to Teams](https://maester.dev/docs/connect-maester/#connect-to-azure-exchange-online-and-teams)"; break }
        "NotConnectedAzureDevOps" { "Not connected to Azure DevOps. See [Connecting to Azure DevOps](https://maester.dev/docs/connect-maester/#connect-to-azure-devops-optional)"; break }
        "NotConnectedGitHub" { "Not connected to GitHub. Call Connect-MtGitHub with an organization name to sign in with the Maester GitHub App, or provide a valid automation token. See [Connect-MtGitHub](https://maester.dev/docs/commands/Connect-MtGitHub)"; break }
        "NotConnectedGraph" { "Not connected to Graph. See [Connect-Maester](https://maester.dev/docs/commands/Connect-Maester#examples)"; break }
        "NotConnectedSharePoint" { "Not connected to SharePoint Online. See [Connecting to SharePoint Online](https://maester.dev/docs/connect-maester/#connect-to-sharepoint-online-optional)"; break }
        "NotConnectedActiveDirectory" { "Not connected to Active Directory. Run ``Connect-Maester -Service ActiveDirectory`` before running Active Directory tests."; break }
        "NotConnectedActiveDirectoryDNS" { "Active Directory DNS data could not be retrieved."; break }
        "NotDotGovDomain" {
            # Name the DMARC check that is running, so the setting works for the row it is shown on.
            $testId = [Maester.Engine.MtSession]::GetCurrentTest()
            if ($testId -notlike 'CISA.MS.EXO.4.*') { $testId = 'CISA.MS.EXO.4.3' }
            "This test is only for federal, executive branch, departments and agencies. To check all domains anyway, add ``{ `"Id`": `"$testId`", `"Parameters`": { `"AllDomains`": true } }`` to TestSettings in your run configuration. See [$testId](https://maester.dev/docs/tests/$testId)"
            break
        }
        "NotLicensedEntraIDP1" { "This test is for tenants that are licensed for Entra ID P1. See [Entra ID licensing](https://learn.microsoft.com/entra/fundamentals/licensing)"; break }
        "NotLicensedEntraIDP2" { "This test is for tenants that are licensed for Entra ID P2. See [Entra ID licensing](https://learn.microsoft.com/entra/fundamentals/licensing)"; break }
        "NotLicensedEntraIDGovernance" { "This test is for tenants that are licensed for Entra ID Governance. See [Entra ID Governance licensing](https://learn.microsoft.com/entra/fundamentals/licensing#microsoft-entra-id-governance)"; break }
        "NotLicensedEntraWorkloadID" { "This test is for tenants that are licensed for Entra Workload ID. See [Entra Workload ID licensing](https://learn.microsoft.com/entra/workload-id/workload-identities-faqs)"; break }
        "NotLicensedEop" { "This test is for tenants that are licensed for Exchange Online Protection. See [Exchange Online Protection service description](https://learn.microsoft.com/office365/servicedescriptions/exchange-online-protection-service-description/exchange-online-protection-service-description)"; break }
        "NotLicensedExoDlp" { "This test is for tenants that are licensed for Exchange Online DLP. See [Microsoft Purview Data Loss Prevention: Data Loss Prevention (DLP) for Exchange Online, SharePoint Online, and OneDrive for Business](https://learn.microsoft.com/office365/servicedescriptions/microsoft-365-service-descriptions/microsoft-365-tenantlevel-services-licensing-guidance/microsoft-365-security-compliance-licensing-guidance#which-licenses-provide-the-rights-for-a-user-to-benefit-from-the-service-7)"; break }
        "NotLicensedCommunicationsDlp" { "This test is for tenants that are licensed for Microsoft Communications DLP. See [Microsoft 365 security and compliance licensing guidance](https://learn.microsoft.com/office365/servicedescriptions/microsoft-365-service-descriptions/microsoft-365-tenantlevel-services-licensing-guidance/microsoft-365-security-compliance-licensing-guidance)"; break }
        "NotLicensedMdo" { "This test is for tenants that are licensed for Defender for Office 365 Plan 2. See [Microsoft Defender for Office 365 service description](https://learn.microsoft.com/office365/servicedescriptions/office-365-advanced-threat-protection-service-description)"; break }
        "NotLicensedMdoP2" { "This test is for tenants that are licensed for Defender for Office 365 Plan 2. See [Microsoft Defender for Office 365 service description](https://learn.microsoft.com/office365/servicedescriptions/office-365-advanced-threat-protection-service-description)"; break }
        "NotLicensedMdoP1" { "This test is for tenants that are licensed for Defender for Office 365 Plan 1. See [Microsoft Defender for Office 365 service description](https://learn.microsoft.com/office365/servicedescriptions/office-365-advanced-threat-protection-service-description)"; break }
        "NotLicensedAdvAudit" { "This test is for tenants that are licensed for Advanced Audit. See [Learn about auditing solutions in Microsoft Purview](https://learn.microsoft.com/purview/audit-solutions-overview#licensing-requirements)"; break }
        "LicensedEntraIDPremium" { "This test is for tenants that are not licensed for any Entra ID Premium license. See [Entra ID licensing](https://learn.microsoft.com/entra/fundamentals/licensing)"; break }
        "NotApplicable" { "This test does not apply to this tenant."; break }
        "NotSupported" { "This test relies on capabilities not currently available (e.g., cmdlets that are not available on all platforms, Resolve-DnsName)"; break }
        "NotSupportedAppPermission" { "This test relies on Graph APIs that don't support application permissions. Re-run Maester with a user signed in to view the results for this test."; break }
        "NotSupportedAzureDevOpsAppPermission" { "This test relies on Azure DevOps APIs that only work for a signed-in user, not for service principals or managed identities. Re-run Maester after ``Connect-ADOPS`` with a user account to view the results for this test."; break }
        "LimitedPermissions" { "This test relies on privileged (i.e., ReadWrite) permissions."; break }
        "NotLicensedDefenderXDR" { "This test is for tenants that are licensed for Microsoft Defender XDR. See [Microsoft Defender XDR prerequisites](https://learn.microsoft.com/defender-xdr/prerequisites#licensing-requirements)"; break }
        "NotLicensedIntune" { "This test is for tenants that are licensed for Microsoft Intune. See [Intune licensing](https://learn.microsoft.com/intune/intune-service/fundamentals/licenses)"; break }
        "NotAuthorized" { "This test was skipped because the user is not authorized to perform the required operation."; break }
        "NotLicensedEntraIDP2OrGovernance" { "This test requires Entra ID P2 or Entra ID Governance licensing. See [Entra ID licensing](https://learn.microsoft.com/entra/fundamentals/licensing)"; break }
        "Error" { $SkippedBecause; break }
        default { $SkippedBecause; break }
    }
}
