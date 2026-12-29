Windows versions that are out of support no longer get security updates, so known vulnerabilities on them stay open for good. They also lack newer protections, such as Credential Guard, modern Kerberos encryption defaults and LSA protection. One such machine is often enough for an attacker to gain a foothold and collect credentials.

This check lists enabled computer accounts whose `operatingSystemVersion` is 4.x, 5.x or 6.x, or whose `operatingSystem` starts with Windows NT: Windows NT 4.0, and Windows XP and Windows Server 2003 to Windows 8.1 and Windows Server 2012 R2. It does not cover Windows 10 or 11 feature releases that are out of support, or systems covered by Extended Security Updates. The values are reported by the machines themselves, so an account for a machine that was rebuilt may be out of date.

#### Remediation action

1. Disable the accounts of machines that no longer exist (check "Last sign-in").
2. Upgrade or replace the rest. Where that is not yet possible, isolate them on the network, enrol them in Extended Security Updates if eligible, and add them to `ADSEC.Exclusions` for `ADSEC.1012` with the plan.

#### Related links

- [Microsoft Learn: Windows Server release information and lifecycle](https://learn.microsoft.com/windows-server/get-started/windows-server-release-info)
- [Microsoft Learn: Lifecycle FAQ - Extended Security Updates](https://learn.microsoft.com/lifecycle/faq/extended-security-updates)
- [ANSSI Active Directory checklist: domain controllers with an obsolete operating system (vuln_dc_obsolete)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dc_obsolete)

<!--- Results --->
%TestResult%
