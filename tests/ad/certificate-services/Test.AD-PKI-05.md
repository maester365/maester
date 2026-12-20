Published authentication templates should prevent private-key export.

Only templates published by an Enterprise CA in the connected forest are evaluated. Enrollment ACLs and complete ESC attack paths are outside the scope.

Published authentication templates disable private-key export. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Certificate Templates (certtmpl.msc) or Certification Authority (certsrv.msc)](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates) and locate the objects in the result table.
2. In certtmpl.msc, clear Allow private key to be exported under Request Handling for the listed authentication templates. Pilot a replacement template and re-enroll clients; changing the template does not make previously exported keys nonexportable. Keep an approved exception where an application requires exportable keys.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
