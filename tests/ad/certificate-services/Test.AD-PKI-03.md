Published enrollment-agent templates should gate issuance.

Only templates published by an Enterprise CA in the connected forest are evaluated. Enrollment ACLs and complete ESC attack paths are outside the scope.

Published enrollment-agent templates gate issuance. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Certificate Templates (certtmpl.msc) or Certification Authority (certsrv.msc)](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates) and locate the objects in the result table.
2. In certtmpl.msc, require manager approval or authorized signatures for Certificate Request Agent templates. Review enrollment ACLs and CA enrollment-agent restrictions separately. Those restrictions are outside this check, so it is an ESC3 configuration warning, not proof of arbitrary enrollment.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
