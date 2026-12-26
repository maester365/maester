Every user, group and computer in a domain gets a security identifier made of the domain's SID and a relative identifier (RID). The RID master hands out blocks of RIDs to the domain controllers from a global space of about 1.07 billion (2^30), which cannot be reused or reset. Scripts that create and delete objects in a loop, failed provisioning, or an attacker creating accounts in bulk (for example through the machine account quota, `ADSEC.7002`) can use it up. When it runs out, no new account of any kind can be created in the domain, and the only remedies are unlocking the 31st bit or a new domain.

To protect the last of the space, the RID master stops issuing RID pools when 10% of the global space is left, and records that by setting `msDS-RIDPoolAllocationEnabled` to FALSE on the RID Manager object; domain controllers then create accounts only until their current pools are used up. This check reads `rIDAvailablePool` and `msDS-RIDPoolAllocationEnabled` on `CN=RID Manager$,CN=System` and fails when less than 10% of the space is left, or when allocation is blocked. The percentage left is shown in every result.

#### Remediation action

1. Find out what is using RIDs: look for objects created and deleted in bulk (deleted objects and the `whenCreated` of recent accounts), and for Directory-Services-SAM events 16656, 16657 and 16658 on the RID master.
2. Stop the cause before anything else, and reduce the machine account quota (`ADSEC.7002`).
3. When allocation is blocked and the cause is fixed, an administrator can lift the block once by setting `msDS-RIDPoolAllocationEnabled` to TRUE, as Microsoft documents. Unlocking the 31st bit doubles the space but cannot be undone and needs Windows Server 2012 or later on every domain controller; plan it with Microsoft's guidance.
4. Check the state at any time with `dcdiag /test:RidManager /v`.

#### Related links

- [Microsoft Learn: Managing RID issuance](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/managing-rid-issuance)

<!--- Results --->
%TestResult%
