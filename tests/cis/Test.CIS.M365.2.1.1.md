2.1.1 (L2) Ensure Safe Links for Office Applications is Enabled

Safe Links checks links in email, Teams and Office apps when a user clicks them, and blocks known malicious sites even after a message was delivered.

CIS v8 accepts any policy that is turned on and applies broadly:

* the **Standard** or **Strict** preset security policy. Microsoft sets their Safe Links settings and they cannot be changed, so the check only needs the preset to be on;
* a custom Safe Links policy whose rule is turned on and whose settings match the list below.

The **Built-in protection** preset does not meet the recommendation, because Microsoft lets users click through and does not rewrite URLs in it. A rule whose only condition is a list of domains that holds every accepted domain applies to the whole organisation. A qualifying preset or policy that names other recipients, groups or domains, or has exceptions, passes with **Investigate**: confirm it covers the whole organisation. Unlike the CIS v7 version of this check, the highest-priority policy does not have to be the one that meets the settings.

#### Rationale

Safe Links for Office applications extends phishing protection to documents and emails that contain hyperlinks, even after they have been delivered to a user.

#### Impact

User impact associated with this change is minor - users may experience a very short delay when clicking on URLs in Office documents before being directed to the requested site. Users should be informed of the change as, in the event a link is unsafe and blocked, they will receive a message that it has been blocked.

#### Remediation action

The simplest way is to turn on the **Standard** (or **Strict**) preset security policy for all recipients in the [Microsoft Defender portal](https://security.microsoft.com/presetSecurityPolicies) under **Email & collaboration** > **Policies & rules** > **Threat policies** > **Preset security policies**.

To create a custom Safe Links policy instead:

1. Navigate to Microsoft 365 admin center [https://admin.microsoft.com](https://admin.microsoft.com).
2. Under **Email & collaboration** select **Policies & rules**
3. Select **Threat policies** then **Safe Links**
4. Click on **+Create**
5. Name the policy then click **Next**
6. In **Domains** select all valid domains for the organization and **Next**
7. Ensure the following **URL & click protection settings** are defined:

**Email**

* Checked **On: Safe Links checks a list of known, malicious links when users click links in email. URLs are rewritten by default**
* Checked **Apply Safe Links to email messages sent within the organization**
* Checked **Apply real-time URL scanning for suspicious links and links that point to files**
* Checked **Wait for URL scanning to complete before delivering the message**
* Unchecked **Do not rewrite URLs, do checks via Safe Links API only**.

**Teams**

* Checked **On: Safe Links checks a list of known, malicious links when users click links in Microsoft Teams. URLs are not rewritten**.

**Office 365 Apps**

* Checked On: **Safe Links checks a list of known, malicious links when users click links in Microsoft Office apps. URLs are not rewritten**

**Click protection settings**

* Checked: **Track user clicks**
* Unchecked: **Let users click through the original URL**
* There is no recommendation for organization branding

8. Click **Next** twice and finally **Submit**.

##### PowerShell

1. Connect using `Connect-ExchangeOnline`.
2. Run the following PowerShell script to create a policy at highest priority that will apply to all valid domains on the tenant:

```powershell
# Create the Policy
$params = @{
    Name                     = "CIS SafeLinks Policy"
    EnableSafeLinksForEmail  = $true
    EnableSafeLinksForTeams  = $true
    EnableSafeLinksForOffice = $true
    TrackClicks              = $true
    AllowClickThrough        = $false
    ScanUrls                 = $true
    EnableForInternalSenders = $true
    DeliverMessageAfterScan  = $true
    DisableUrlRewrite        = $false

}
New-SafeLinksPolicy @params
# Create the rule for all users in all valid domains and associate with Policy
New-SafeLinksRule -Name "CIS SafeLinks" -SafeLinksPolicy "CIS SafeLinks Policy" -RecipientDomainIs (Get-AcceptedDomain).Name -Priority 0

```

#### Related links

* [Microsoft 365 Admin Center](https://admin.microsoft.com)
* [Set-SafeLinksPolicy](https://learn.microsoft.com/powershell/module/exchangepowershell/set-safelinkspolicy?view=exchange-ps)
* [Set up Safe Links policies in Microsoft Defender for Office 365](https://learn.microsoft.com/defender-office-365/safe-links-policies-configure?view=o365-worldwide)
* [Preset security policies in cloud organizations](https://learn.microsoft.com/defender-office-365/preset-security-policies?view=o365-worldwide)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 2.1.1](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
