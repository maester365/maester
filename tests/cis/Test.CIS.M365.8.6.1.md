Users can report security concerns in Microsoft Teams, and reported items go only to the organization's reporting mailbox.

Users can report a suspicious Teams message, call or meeting for analysis. Three settings must all be in place:

* **Teams admin center:** **Report a security concern** is **On** (the default), so users can report items in Teams.
* **Microsoft Defender portal, Teams user reported settings:** **Monitor reported items in Microsoft Teams** is checked. It is on by default in new tenants; existing tenants need to turn it on.
* **Reported item destinations:** **Send the reported items to** is **My reporting mailbox only**, with the organisation's monitored reporting mailbox selected. In PowerShell that is `ReportChatMessageEnabled` False, `ReportChatMessageToCustomizedAddressEnabled` True and a mailbox in `ReportChatMessageAddresses`.

CIS v8 audits only these Teams settings. The Outlook reporting addresses (`ReportJunkAddresses`, `ReportNotJunkAddresses`, `ReportPhishAddresses`) that CIS v7 also checked are shown in the result for information. The check needs a Microsoft Defender for Office 365 Plan 1 or Plan 2, or Microsoft Defender XDR, licence.

#### Rationale

Users will be able to more quickly and systematically alert administrators of suspicious malicious messages within Teams. The content of these messages may be sensitive in nature and therefore should be kept within the organization and not shared with Microsoft without first consulting company policy.

>Note
>
>* The reported message remains visible to the user in the Teams client.
>* Users can report the same message multiple times.
>* The message sender isn't notified that messages were reported.

#### Impact

Enabling message reporting has an impact beyond just addressing security concerns. When users of the platform report a message, the content could include messages that are threatening or harassing in nature, possibly stemming from colleagues.
Due to this the security staff responsible for reviewing and acting on these reports should be equipped with the skills to discern and appropriately direct such messages to the relevant departments, such as Human Resources (HR).

#### Remediation action

1. Navigate to [Microsoft Teams Admin Center](https://admin.teams.microsoft.com).
2. Select **Settings & policies** > **Global (Org-wide default) settings**.
3. Select **Messaging** to open the **messaging settings** section.
4. Set **Report a security concern** to **On**.
5. Next, navigate to [Microsoft 365 Defender](https://security.microsoft.com).
6. Go to **Settings** > **Email & collaboration** > **Teams user reported settings**.
7. Under **Microsoft Teams**, check **Monitor reported items in Microsoft Teams**.
8. Under **Reported item destinations**, set **Send the reported items to** to **My reporting mailbox only** and select the organisation's monitored reporting mailbox, then **Save**.

##### PowerShell

1. Connect to Teams PowerShell using `Connect-MicrosoftTeams` and to Exchange Online PowerShell using `Connect-ExchangeOnline`.
2. Run the following command:

```powershell
Set-CsTeamsMessagingPolicy -Identity Global -AllowSecurityEndUserReporting $true
```

3. Change the reporting mailbox in the following script and run it:

```powershell
$usersub = "userreportedmessages@fabrikam.com" # Change this.
$params = @{
    Identity = "DefaultReportSubmissionPolicy"
    ReportChatMessageEnabled = $false
    ReportChatMessageToCustomizedAddressEnabled = $true
    ReportChatMessageAddresses = $usersub
}
Set-ReportSubmissionPolicy @params
```

The report submission policy is created the first time anyone opens the user reported settings in the Defender portal. If `Get-ReportSubmissionPolicy` returns nothing, use the portal steps above, or open the settings page once before running the script.

#### Related links

* [Microsoft Teams admin center - Settings & policies](https://admin.teams.microsoft.com/one-policy/settings)
* [Microsoft Defender portal - Teams user reported settings](https://security.microsoft.com/securitysettings/teamsUserSubmission)
* [User reported settings in Teams](https://learn.microsoft.com/defender-office-365/submissions-teams)
* [Configure user reported message settings](https://learn.microsoft.com/defender-office-365/submissions-user-reported-messages-custom-mailbox)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 8.6.1](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
