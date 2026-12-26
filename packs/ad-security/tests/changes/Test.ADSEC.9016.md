When two domain controllers create objects with the same name, or accounts with the same `sAMAccountName`, before replicating, Active Directory keeps one and renames the other: the name gets a line break, `CNF:` and the object's GUID, or the account name becomes `$DUPLICATE-<number>`. The renamed copy keeps whatever group memberships and permissions it was given, so it can be a forgotten account with access, a group that no longer receives members, or a duplicate DNS zone, DHCP authorisation or GPO container that confuses administrators and tools.

This check lists such objects in the domain and configuration partitions.

#### Remediation action

1. For each conflict, compare the two copies and decide which one is correct; the renamed copy is not always the wrong one, especially for DNS zones.
2. Move anything still needed (members, permissions, links) to the copy you keep, then delete the other after a backup.
3. If conflicts keep appearing, look for a script or provisioning tool creating the same objects on several domain controllers.

<!--- Results --->
%TestResult%
