When BitLocker keys are backed up to Active Directory, each recovery password is stored in an `msFVE-RecoveryInformation` object below the computer, in the confidential attributes `msFVE-RecoveryPassword` and `msFVE-KeyPackage`. Older Windows versions also stored the TPM owner password, in `msTPM-OwnerInformation` on the computer or on objects in the TPM Devices container. Anyone who can read a recovery password can unlock that computer's disk: with the disk in hand, or a stolen laptop, they can read every file on it, including cached credentials, and change the system offline to take control of it. A server's disk exposes the data of every service it runs.

Only principals with control access on a confidential attribute can read it, but that right is also part of "All extended rights" and full control, which are often granted broadly on OUs or computers without that effect in mind. This check reads the permissions of every BitLocker recovery object and TPM object and lists principals outside Tier 0 that can read them, with how many computers they cover. The owner of an object counts as a reader, because an owner can grant itself access; so does the owner of the computer a recovery object sits under, because it can add a permission that the recovery object inherits. The computer itself, which creates and owns its recovery objects, is not listed. Help desk groups that recover disks are usually intended readers: exclude them with `ADSEC.Exclusions` for `ADSEC.4019`. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

The ASD ISM asks for full disk encryption of media (ISM-0459); the keys that unlock it need the same protection as the data. The check is rated High: one recovery password opens a whole disk with no other control in the way, and a single broad grant on an OU exposes the key of every computer below it.

#### Remediation action

1. Remove "All extended rights" and full control from principals that do not need them, on the OUs and computers concerned.
2. Grant read access to recovery information explicitly, to the group that recovers disks, on the OUs that hold the computers (the Delegation of Control wizard has no task for this: add control access on `msFVE-RecoveryPassword` for `msFVE-RecoveryInformation` objects).
3. Make Domain Admins the owner of computers owned by ordinary users (see `ADSEC.4011`).
4. After a key has been read by someone who should not have it, rotate it: `manage-bde -protectors` on the computer, and back up the new key.

#### Related links

- [Microsoft Learn: BitLocker recovery overview](https://learn.microsoft.com/windows/security/operating-system-security/data-protection/bitlocker/recovery-overview)
- [Microsoft Learn: ms-FVE-RecoveryPassword attribute](https://learn.microsoft.com/windows/win32/adschema/a-msfve-recoverypassword)
- [ASD Information Security Manual (ISM-0459)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Unsecured Credentials (T1552)](https://attack.mitre.org/techniques/T1552/)
- [MITRE ATT&CK: Direct Volume Access (T1006)](https://attack.mitre.org/techniques/T1006/)

<!--- Results --->
%TestResult%
