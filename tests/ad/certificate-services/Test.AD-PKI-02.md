Published templates should gate certificates with unrestricted purposes.

Only templates published by an Enterprise CA in the connected forest are evaluated. Enrollment ACLs and complete ESC attack paths are outside the scope.

Published unrestricted-purpose templates gate issuance. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Certificate Templates (certtmpl.msc) or Certification Authority (certsrv.msc)](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates) and locate the objects in the result table.
2. In certtmpl.msc, define only the required Application Policies instead of Any Purpose or no EKU. If unrestricted certificates are required, gate issuance through manager approval or authorized signatures and review enrollment permissions. This checks ESC2 prerequisites, not an exploitable attack path.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
