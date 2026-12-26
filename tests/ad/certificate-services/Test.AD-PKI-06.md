Published authentication certificate validity should be bounded.

Only templates published by an Enterprise CA in the connected forest are evaluated. Enrollment ACLs and complete ESC attack paths are outside the scope.

Published authentication template validity is bounded. This is lifecycle hygiene and is rated Low because a failure alone is not proof of compromise.

#### Remediation action

1. Open [Certificate Templates (certtmpl.msc) or Certification Authority (certsrv.msc)](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates) and locate the objects in the result table.
2. In certtmpl.msc, shorten the Validity period on the listed template and verify that autoenrollment renews certificates early enough. Use MaximumValidityDays to match your approved certificate lifecycle. This is lifecycle hygiene; no universal public-TLS validity rule is applied to internal authentication certificates.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
