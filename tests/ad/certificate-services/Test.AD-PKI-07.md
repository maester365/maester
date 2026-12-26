Published Enterprise CA certificates should be currently valid with renewal time remaining.

All CA certificates published on Enterprise CA enrollment objects are evaluated, including older renewal certificates. This is directory publication inventory, not a remote CA registry audit.

Published Enterprise CA certificates have renewal time remaining. This is lifecycle hygiene and is rated Low because a failure alone is not proof of compromise.

#### Remediation action

1. Open [Certificate Templates (certtmpl.msc) or Certification Authority (certsrv.msc)](https://learn.microsoft.com/windows-server/identity/ad-cs/certification-authority-role) and locate the objects in the result table.
2. Open certsrv.msc on the listed CA and plan CA certificate renewal with the PKI owner. Publish the renewed chain and validate dependent systems before the deadline. Renew or remove obsolete published CA certificates through your approved PKI lifecycle.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/windows-server/identity/ad-cs/certification-authority-role)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
