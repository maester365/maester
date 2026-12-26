Authentication mechanism assurance links an issuance policy (an OID object with `msDS-OIDToGroupLink`) to a universal group: whoever signs in with a certificate carrying that policy gets the group in their Kerberos ticket, without being a member. It is designed to grant extra access only to smart card sign-ins. If a template that carries such a policy can be enrolled in by ordinary users, they all get the group's access, which may be privileged. This is the attack known as ESC13.

This check lists published authentication templates that carry a group-linked issuance policy, can be enrolled in by principals outside Tier 0 without approval, and the group each policy grants.Only templates published by an enterprise CA are considered: an unpublished template cannot be used. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

1. Restrict Enroll on each template to the users meant to receive the group's access, or require CA certificate manager approval.
2. Check what the linked group can do; if it is privileged, treat the template as Tier 0.
3. Remove links that are no longer needed (clear `msDS-OIDToGroupLink` on the OID object).

#### Related links

- [Microsoft Learn: Authentication Mechanism Assurance for AD DS](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2008-R2-and-2008/dd378897(v=ws.10))- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
