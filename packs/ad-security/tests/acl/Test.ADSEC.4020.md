Sites tell Windows which domain controllers a computer should use and which site-linked GPOs apply to it: a computer belongs to the site whose subnet contains its IP address. Whoever controls that mapping controls where computers authenticate and which Group Policy they receive. A principal that can create a site owns it, and an owner can link any GPO to it; if it can also create a subnet, or change the site a subnet points to (`siteObject`), it can put any range of computers in its own site and apply its own GPO to them. Control of site links and bridges lets it change replication paths and schedules, delaying password resets and account lockouts reaching other sites.

This check reads the permissions of the Sites container, the Subnets container and every subnet, and the Inter-Site Transports container with its transports, site links and site link bridges, in the configuration partition. It lists principals outside Tier 0 that own one of these objects, or have full control, change permissions, change owner, write every property, write `siteObject`, `siteList` or `siteLinkList`, or create sites, subnets, site links or bridges. Permissions on the site objects themselves are reported by `ADSEC.6004`, because every right that controls a site lets its holder link GPOs to it. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

Network teams sometimes maintain subnets: if that is delegated on purpose, limit it to creating and changing subnets, and exclude the group with `ADSEC.Exclusions` for `ADSEC.4020`.

#### Remediation action

1. Remove the permissions listed in **Active Directory Sites and Services** (or with `dsacls`) on the objects concerned, and make Enterprise Admins the owner of objects owned by others.
2. Check the subnets for ranges that point to unexpected sites, and the site links for changed costs or schedules.
3. Review the GPOs linked to each site (`ADSEC.6004`).

#### Related links

- [Microsoft Learn: Understanding Active Directory site topology](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/understanding-active-directory-site-topology)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)

<!--- Results --->
%TestResult%
