LDAP over TLS (LDAPS, port 636 and 3269), and other TLS services on a domain controller such as Remote Desktop, use the Windows TLS provider (Schannel). SSL 3.0, TLS 1.0 and TLS 1.1 have known weaknesses (POODLE, BEAST, weak hash functions in the handshake) and were retired by the IETF in RFC 8996; a server that still accepts them lets an attacker in the middle push a client down to a version it can attack. Clients that still need them are long out of support.

This check reads the Windows build and, for each of SSL 3.0, TLS 1.0 and TLS 1.1, the `Enabled` value under `HKLM\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\<version>\Server` on each domain controller. A protocol counts as accepted when `Enabled` is not 0, or when it is not set and the Windows version accepts it by default: SSL 3.0 before Windows Server 2016, and TLS 1.0 and 1.1 before Windows Server 2025. It does not check whether the domain controller has a certificate for LDAPS; the setting applies to all its TLS services. It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Find clients that still use the old versions: turn on Schannel event logging, or look for LDAPS connections by protocol in network logs, and update or retire them.
2. On each domain controller listed, set `Enabled` = 0 (and `DisabledByDefault` = 1) under the `Server` and `Client` keys of `SSL 3.0`, `TLS 1.0` and `TLS 1.1`, for example with Group Policy Preferences registry items in a GPO linked to the Domain Controllers OU, then restart the domain controller.
3. Make sure TLS 1.2 is enabled (and TLS 1.3 on Windows Server 2022 and later) before turning the old versions off.

#### Related links

- [Microsoft Learn: Transport Layer Security (TLS) registry settings](https://learn.microsoft.com/windows-server/security/tls/tls-registry-settings)
- [Microsoft Learn: TLS 1.0 and TLS 1.1 deprecation in Windows](https://learn.microsoft.com/windows/win32/secauthn/tls-10-11-deprecation-in-windows)
- [IETF RFC 8996: Deprecating TLS 1.0 and TLS 1.1](https://www.rfc-editor.org/rfc/rfc8996)
- [ASD Information Security Manual (ISM-1139)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Adversary-in-the-Middle (T1557)](https://attack.mitre.org/techniques/T1557/)
- [MITRE ATT&CK: Network Sniffing (T1040)](https://attack.mitre.org/techniques/T1040/)

<!--- Results --->
%TestResult%
