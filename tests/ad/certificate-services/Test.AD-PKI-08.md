Published Enterprise CA certificates should avoid weak signature algorithms.

All CA certificates published on Enterprise CA enrollment objects are evaluated, including older renewal certificates. This is directory publication inventory, not a remote CA registry audit.

Published Enterprise CA certificates avoid weak signatures. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Certificate Templates (certtmpl.msc) or Certification Authority (certsrv.msc)](https://learn.microsoft.com/windows-server/identity/ad-cs/certification-authority-role) and locate the objects in the result table.
2. Renew the CA certificate with a supported SHA-2 or stronger signature algorithm, publish the chain, and validate relying-party compatibility. A changed CA hashing setting alone does not change an already issued CA certificate.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/windows-server/identity/ad-cs/certification-authority-role)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
