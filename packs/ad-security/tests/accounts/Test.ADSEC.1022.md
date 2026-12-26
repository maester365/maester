A computer's `dNSHostName` normally matches its account name (`sAMAccountName` without the `$`). Certificates for computers are issued for the DNS host name, so a computer account whose host name has been set to another computer's name, for example a domain controller's, could obtain a certificate that authenticates as that computer (CVE-2022-26923, "Certifried"). The May 2022 updates block this on domain controllers and certification authorities, but a mismatch that remains is either left over from such an attempt or a sign that someone can change these attributes.

This check lists computer accounts whose host name (the first label of `dNSHostName`) differs from the account name, allowing for account names cut to 15 characters. Renamed computers update both attributes, so a mismatch is unusual.

#### Remediation action

1. Find out who changed the attribute and when (`repadmin /showobjmeta`), and treat an unexplained change to a privileged computer's name as an incident.
2. Correct `dNSHostName`, or rename or rejoin the computer.
3. Make sure domain controllers and certification authorities have the May 2022 and later updates and are in full enforcement mode for certificate mapping.

#### Related links

- [Microsoft Support: KB5014754, certificate-based authentication changes on Windows domain controllers](https://support.microsoft.com/topic/kb5014754-certificate-based-authentication-changes-on-windows-domain-controllers-ad2c23b0-15d8-4340-a468-4d4f3b188f16)
- [Microsoft Learn: DNS-Host-Name attribute](https://learn.microsoft.com/windows/win32/adschema/a-dnshostname)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
