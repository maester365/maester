A fine-grained password policy (password settings object, PSO) takes effect for the users it is applied to directly, and for the members of the **global security groups** it is applied to. Applied to a domain local or universal group, a distribution group or a computer, it has no effect: the accounts it was meant for silently get the domain's default policy, or another PSO. This is a common mistake when a stricter policy is set up for administrators or service accounts.

This check lists each assignment of a PSO to a group or object through which it does not apply. Reading PSOs needs Domain Admins rights by default; when the Password Settings Container cannot be read, the result is Investigate.

#### Remediation action

1. Apply the policy to the users directly, or to a global security group that contains them:
   ```powershell
   Add-ADFineGrainedPasswordPolicySubject -Identity <policy> -Subjects <global group>
   Remove-ADFineGrainedPasswordPolicySubject -Identity <policy> -Subjects <group listed>
   ```
2. Check the result for a few accounts with `Get-ADUserResultantPasswordPolicy`.

#### Related links
- [Microsoft Learn: Fine-grained password policies](https://learn.microsoft.com/windows-server/identity/ad-ds/get-started/adac/fine-grained-password-policies)
- [MITRE ATT&CK: Brute Force (T1110)](https://attack.mitre.org/techniques/T1110/)

<!--- Results --->
%TestResult%
