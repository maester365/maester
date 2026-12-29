Cert Publishers lets its members publish certificates to user and computer objects in the domain, and it has write access to parts of the public key services configuration. It should hold only the computer accounts of the enterprise certification authorities (CAs). Any other member can tamper with published certificates and certificate revocation lists, which can support certificate-based attacks.

This check lists direct members that are not the computer account of an enterprise CA registered in this forest. CAs from other domains appear as foreign security principals and are also listed for review.

#### Remediation action

1. Remove members that are not CA computers:
   ```powershell
   Remove-ADGroupMember -Identity 'Cert Publishers' -Members <sAMAccountName>
   ```
2. Add expected members from other domains to `ADSEC.Exclusions` for `ADSEC.3015`.

#### Related links

- [Microsoft Learn: Active Directory security groups](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups)

<!--- Results --->
%TestResult%
