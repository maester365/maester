Zerologon (CVE-2020-1472) let anyone who could reach a domain controller over the network set its computer account's password to empty, through a flaw in the Netlogon protocol's cryptography, and so take over the domain. The fix, enforced on all domain controllers since February 2021, requires secure RPC for every Netlogon secure channel. Two settings can still undo it: the **Domain controller: Allow vulnerable Netlogon secure channel connections** policy (`VulnerableChannelAllowList`), which exempts the accounts it names, and, on domain controllers without the enforcement update, `FullSecureChannelProtection` = 0. An exempted account can be impersonated with the original attack.

This check reads both values under `HKLM\SYSTEM\CurrentControlSet\Services\Netlogon\Parameters` on each domain controller and lists the exemptions. It does not attempt the attack, and does not check whether the domain controllers have the 2020 updates: domain controllers on unsupported versions of Windows are reported by `ADSEC.1012`. It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Update or replace the devices that needed the exemption (look for events 5827 to 5831 in the System log of the domain controllers).
2. Remove the accounts from **Domain controller: Allow vulnerable Netlogon secure channel connections**, or set it to **Not Defined**, in the GPO that sets it.
3. Delete `FullSecureChannelProtection` = 0 where it is set, and install current updates on every domain controller.

#### Related links

- [Microsoft Support: How to manage the changes in Netlogon secure channel connections (CVE-2020-1472)](https://support.microsoft.com/topic/how-to-manage-the-changes-in-netlogon-secure-channel-connections-associated-with-cve-2020-1472-f7e8cc17-0309-1d6a-304e-5ba73cd1a11e)
- [MITRE ATT&CK: Exploitation of Remote Services (T1210)](https://attack.mitre.org/techniques/T1210/)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.5.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
