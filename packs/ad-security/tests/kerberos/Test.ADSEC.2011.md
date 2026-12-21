`altSecurityIdentities` maps certificates (and other identities) to an account for certificate sign-in. Mappings by issuer and subject (`X509:<I>...<S>...`), subject only (`X509:<S>...`) or e-mail address (`X509:<RFC822>...`) are weak: anyone who can get a certificate with a matching name, for example from a template that lets the requester supply the subject, can sign in as the account. Microsoft's certificate-based authentication hardening (KB5014754) treats these as weak and, in full enforcement, rejects them.

This check lists accounts with at least one weak X.509 mapping. Mappings by issuer and serial number (`<I>...<SR>`), subject key identifier (`<SKI>`) or public key hash (`<SHA1-PUKEY>`) are strong and not reported.

#### Remediation action

1. Replace each weak mapping with a strong one for the same certificate, then remove the weak value:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -Remove @{ altSecurityIdentities = '<weak value>' } -Add @{ altSecurityIdentities = 'X509:<I><issuer><SR><serial number, reversed bytes>' }
   ```
2. Remove mappings for certificates that are no longer used.
3. Move domain controllers to full enforcement of strong certificate mapping when no weak mappings are left.

#### Related links

- [Microsoft Support: KB5014754 Certificate-based authentication changes on Windows domain controllers](https://support.microsoft.com/topic/kb5014754-certificate-based-authentication-changes-on-windows-domain-controllers-ad2c23b0-15d8-4340-a468-4d4f3b188f16)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
