A disabled account in a privileged group becomes a full administrator again the moment someone enables it, and enabling an account draws far less attention than adding one to Domain Admins. Disabled leavers' accounts that keep their group memberships are a common way for access to come back.

This check lists disabled accounts that are direct or nested members of Tier 0 groups. The `krbtgt` account is left out. Tier 0 accounts are the members, direct or nested, of the groups Active Directory protects (Administrators, Domain Admins, Enterprise Admins, Schema Admins, the operator groups and others), plus any SIDs in the `ADSEC.ExtraTier0Sids` setting.

#### Remediation action

Remove the memberships, after confirming the account is not about to be re-enabled for a reason:

```powershell
Remove-ADGroupMember -Identity '<group>' -Members <sAMAccountName>
```

#### Related links

- [Microsoft Learn: Implementing least-privilege administrative models](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models)

<!--- Results --->
%TestResult%
