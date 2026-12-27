Published Enterprise CA certificates should use strong public keys.

All CA certificates published on Enterprise CA enrollment objects are evaluated, including older renewal certificates. This is directory publication inventory, not a remote CA registry audit.

Published Enterprise CA certificates use strong public keys. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Certificate Templates (certtmpl.msc) or Certification Authority (certsrv.msc)](https://learn.microsoft.com/windows-server/identity/ad-cs/certification-authority-role) and locate the objects in the result table.
2. Plan CA key renewal with an approved algorithm and key size, publish the renewed chain, and verify relying parties. This can require a staged PKI migration and does not attest hardware protection or effective trust.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/windows-server/identity/ad-cs/certification-authority-role)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
