Channel email addresses let a user send an email into a Teams channel. An attacker who learns or guesses such an address can post content into the channel, which members may trust because it appears in the team. Blocking this removes a path for unsolicited and phishing content into channels.

CIS v8 accepts two states: **Users can send emails to a channel email address** is off, or it is on and **Accept channel email from these SMTP domains** lists at least one domain. When the setting is off, channel members can still post in Teams; only the email-to-channel entry point is closed. When it is on, only mail from the listed domains reaches the channel.

#### Remediation action

1. Sign in to the [Microsoft Teams admin center](https://admin.teams.microsoft.com).
2. Go to **Settings & policies** > [**Global (Org-wide default) settings**](https://admin.teams.microsoft.com/one-policy/settings) and select **Teams** to open the **Teams settings** section.
3. Under **Email integration**, turn off **Users can send emails to a channel email address**, or keep it on and add the approved domains under **Accept channel email from these SMTP domains**.
4. Select **Save**.

##### PowerShell

1. Connect to Teams PowerShell using `Connect-MicrosoftTeams`.
2. Run the following command:

```powershell
Set-CsTeamsClientConfiguration -Identity Global -AllowEmailIntoChannel $false
# Or keep channel email and accept it only from approved domains:
Set-CsTeamsClientConfiguration -Identity Global -AllowEmailIntoChannel $true -RestrictedSenderList 'contoso.com;fabrikam.com'
```

#### Related links

* [Microsoft Teams admin center - Settings & policies](https://admin.teams.microsoft.com/one-policy/settings)
* [Set-CsTeamsClientConfiguration](https://learn.microsoft.com/powershell/module/microsoftteams/set-csteamsclientconfiguration)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 8.1.2](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
