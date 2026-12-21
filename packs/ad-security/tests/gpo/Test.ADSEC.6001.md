The LAN Manager (LM) hash is a weak, unsalted hash format from the 1980s. It splits a password into two seven-character halves and upper-cases them, so an LM hash can be cracked in minutes. Windows has not stored LM hashes by default since Windows Vista and Server 2008, but a Group Policy setting can turn storage back on. Every password changed while it applies is then stored in a form an attacker who reaches the directory database can recover almost at once.

This check reads the security template (`GptTmpl.inf`) of every Group Policy object in SYSVOL and lists those that set **Network security: Do not store LAN Manager hash value on next password change** to **Disabled**. It reports the setting whether or not the GPO is linked, because a GPO can be linked at any time.

#### Remediation action

1. Open each GPO listed in the Group Policy Management Console and go to **Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > Security Options**.
2. Set **Network security: Do not store LAN Manager hash value on next password change** to **Enabled**, or to **Not Defined** to keep the secure default.
3. Existing LM hashes stay until each password changes again. Require a password change for accounts whose password was set while the setting applied.
4. Set **Network security: LAN Manager authentication level** to **Send NTLMv2 response only. Refuse LM & NTLM** where the estate allows it.

#### Related links

- [Microsoft Learn: Do not store LAN Manager hash value on next password change](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/network-security-do-not-store-lan-manager-hash-value-on-next-password-change)
- [Microsoft Learn: Prevent Windows from storing a LAN Manager hash](https://learn.microsoft.com/troubleshoot/windows-server/windows-security/prevent-windows-store-lm-hash-password)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1055)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
