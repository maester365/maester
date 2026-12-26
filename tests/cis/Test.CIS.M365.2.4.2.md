The Strict preset security policy applies its strongest protections to the recipients selected for Exchange Online Protection and Defender for Office 365.

Executives, finance staff and administrators are the usual targets of spear phishing and whaling. Microsoft maintains the Standard and Strict preset security policies and updates them as threats change. Strict has the most aggressive settings for spam, phishing, malware, spoofing, impersonation, Safe Links and Safe Attachments, which suits the accounts that are most likely to be targeted and most valuable to compromise.

The test reads the Strict preset rules for Exchange Online Protection and Defender for Office 365, the Strict anti-phishing policy and the accounts tagged as priority accounts. It passes when:

* both rules exist and are enabled;
* each rule applies to every priority account. A rule with no recipient condition applies to all recipients. `SentTo`, `SentToMemberOf` and `RecipientDomainIs` combine with AND;
* no priority account is excluded by `ExceptIfSentTo` or `ExceptIfRecipientDomainIs`;
* every priority account is a **protected custom user** (`TargetedUsersToProtect`) of the Strict anti-phishing policy, with user impersonation protection on (`EnableTargetedUserProtection`; Exchange ignores the list while it is off).

Group membership is not expanded, so a group condition or group exception gives **Investigate**. So do **trusted senders and domains** (`ExcludedSenders`, `ExcludedDomains`): CIS accepts only those the organization has confirmed are not impersonation attempts. Without tagged priority accounts (CIS 2.4.1), the test can check only the rule state and gives **Investigate**. Microsoft Defender for Office 365 licences are required.

#### Remediation action

1. Sign in to the [Microsoft Defender portal](https://security.microsoft.com).
2. Go to **Email & collaboration** > **Policies & rules** > **Threat policies** > [**Preset security policies**](https://security.microsoft.com/presetSecurityPolicies).
3. Turn on **Strict protection** and select **Manage protection settings**.
4. On **Apply Exchange Online Protection**, select **All recipients**, or **Specific recipients** with the users, groups or domains of your priority accounts. Make sure no exception excludes a priority account.
5. On **Apply Email & collaboration security protection**, do the same.
6. For **Protected custom users**, add your priority accounts and any other internal or external senders who may be impersonated (up to 350).
7. For **Protected custom domains**, optionally add domains of partners and suppliers (up to 50). Your accepted domains are protected automatically.
8. For **Trusted senders and domains**, add only senders and domains that are wrongly identified as impersonation attempts.
9. On **Review and confirm your changes**, select **Confirm**.

#### Related links

* [Microsoft Defender portal - Preset security policies](https://security.microsoft.com/presetSecurityPolicies)
* [Preset security policies in EOP and Microsoft Defender for Office 365](https://learn.microsoft.com/defender-office-365/preset-security-policies)
* [Security recommendations for priority accounts](https://learn.microsoft.com/defender-office-365/priority-accounts-security-recommendations)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 2.4.2](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
