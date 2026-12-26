Kerberos tickets that cross a trust are protected by the trust's key. By default, Microsoft notes, a trust supports RC4 but not AES, until **The other domain supports Kerberos AES Encryption** is selected (which sets `msDS-SupportedEncryptionTypes` on the trusted domain object). RC4 keys are much easier to crack, and Microsoft is removing RC4 as a default from domain controllers, after which RC4-only trusts may stop working. A downlevel trust is a Windows NT 4.0 style trust that cannot use Kerberos at all and relies on NTLM.

This check lists external and forest trusts of the connected domain that are downlevel, or whose trusted domain object lacks the AES encryption types. Trusts within the forest are left out.

#### Remediation action

1. For each trust without AES, confirm the other side supports AES (every supported Windows version does), then on the trust's properties select **The other domain supports Kerberos AES Encryption**, or:
   ```powershell
   ksetup /setenctypeattr <trusted domain> AES128-CTS-HMAC-SHA1-96 AES256-CTS-HMAC-SHA1-96
   ```
   Do it on both sides of a two-way trust.
2. Replace downlevel trusts: remove the trust if the old domain is gone, or upgrade the other side and recreate it as an external or forest trust.

#### Related links

- [Microsoft Learn: Unsupported etype error when accessing a resource in a trusted domain](https://learn.microsoft.com/troubleshoot/windows-server/windows-security/unsupported-etype-error-accessing-trusted-domain)
- [Microsoft Learn: Detect and remediate RC4 usage in Kerberos](https://learn.microsoft.com/windows-server/security/kerberos/detect-remediate-rc4-kerberos)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets (T1558)](https://attack.mitre.org/techniques/T1558/)

<!--- Results --->
%TestResult%
