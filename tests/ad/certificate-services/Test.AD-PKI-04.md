Published authentication templates should include the AD security extension.

Only templates published by an Enterprise CA in the connected forest are evaluated. Enrollment ACLs and complete ESC attack paths are outside the scope.

Published authentication templates include the AD SID security extension. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Certificate Templates (certtmpl.msc) or Certification Authority (certsrv.msc)](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates) and locate the objects in the result table.
2. Remove CT_FLAG_NO_SECURITY_EXTENSION (0x80000) from msPKI-Enrollment-Flag on the listed authentication templates using a controlled directory change. Renew affected certificates and verify strong certificate mapping on domain controllers. This checks the template setting associated with ESC9; it does not read domain-controller mapping enforcement.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
