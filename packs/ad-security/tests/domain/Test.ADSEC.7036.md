Group Policy is only one way a setting reaches a domain controller: it can also be set by hand, by a script or an application installer, or simply never set, and then Windows' default applies. `ADSEC.6017` and `ADSEC.6001` read what GPOs set; this check reads what each domain controller actually has in its registry, so it also sees values set outside Group Policy and defaults that are weaker than guidance.

| Setting | Weak when | Why it matters | Guidance |
| --- | --- | --- | --- |
| `Lsa\RunAsPPL` | not set or 0 | LSA protection runs LSASS as a protected process, so tools that read credentials from its memory need a kernel driver first | ISM-1861; CIS 18.9.27.2; ASD, CISA and NSA |
| `Policies\Microsoft\Windows\System\AllowCustomSSPsAPs` | not set or not 0 | LSASS loads any security package registered with it, a common way to capture every password typed on the domain controller | CIS 18.9.27.1 |
| `Lsa\DsrmAdminLogonBehavior` | 2 | the Directory Services Restore Mode administrator, a local account whose password is rarely changed, can sign in over the network at any time | Windows default (0) |
| `Lsa\LmCompatibilityLevel` | not set (3) or below 5 | the domain controller accepts LM and NTLMv1 responses, which can be cracked or relayed | ISM-1055; CIS 2.3.11.6; ASD, CISA and NSA |
| `Lsa\NoLMHash` | 0 | LAN Manager hashes are stored at the next password change | ISM-1055; ASD, CISA and NSA |
| `Lsa\EveryoneIncludesAnonymous` | 1 | anonymous users get every permission granted to Everyone | CIS 2.3.10.5 |
| `Lsa\LimitBlankPasswordUse` | 0 | local accounts with a blank password can sign in over the network | CIS 2.3.1.2 |

CIS recommends LSA protection with the UEFI lock (1), so that it cannot be turned off by changing the registry alone; 2 (without the lock) also passes here, as the ASD ISM asks only for it to be enabled. `RestrictAnonymous` and `RestrictAnonymousSAM` are not checked, because CIS applies them to member servers only; anonymous access to a domain controller is reported by `ADSEC.3022` and `ADSEC.7024`. Each row names the setting, so a setting that cannot be changed yet can be excluded on its own with `ADSEC.Exclusions` for `ADSEC.7036`. It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Set the values through a GPO linked to the Domain Controllers OU, so they stay set:
   - **Computer Configuration > Policies > Administrative Templates > System > Local Security Authority**: **Configures LSASS to run as a protected process** = Enabled with UEFI Lock, and **Allow Custom SSPs and APs to be loaded into LSASS** = Disabled.
   - **Security Settings > Local Policies > Security Options**: **Network security: LAN Manager authentication level** = Send NTLMv2 response only. Refuse LM & NTLM; **Do not store LAN Manager hash value on next password change** = Enabled; **Network access: Let Everyone permissions apply to anonymous users** = Disabled; **Accounts: Limit local account use of blank passwords to console logon only** = Enabled.
2. Before turning on LSA protection, enable its audit mode and check the CodeIntegrity log for drivers and plug-ins that would be blocked. Before refusing NTLMv1, audit NTLM use to find the clients that still need it.
3. Delete `DsrmAdminLogonBehavior` (or set it to 0) on each domain controller listed, and change the DSRM password (`ntdsutil "set dsrm password"`).
4. Restart the domain controller where needed: LSA protection and custom security packages take effect at the next start.

#### Related links

- [Microsoft Learn: Configure added LSA protection](https://learn.microsoft.com/windows-server/security/credentials-protection-and-management/configuring-additional-lsa-protection)
- [Microsoft Learn: Network security: LAN Manager authentication level](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/network-security-lan-manager-authentication-level)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1055, ISM-1861)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.1.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.10.5)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.11.6)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (18.9.27.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (18.9.27.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [MITRE ATT&CK: OS Credential Dumping: LSASS Memory (T1003.001)](https://attack.mitre.org/techniques/T1003/001/)
- [MITRE ATT&CK: Boot or Logon Autostart Execution: Security Support Provider (T1547.005)](https://attack.mitre.org/techniques/T1547/005/)
- [MITRE ATT&CK: Adversary-in-the-Middle (T1557)](https://attack.mitre.org/techniques/T1557/)

<!--- Results --->
%TestResult%
