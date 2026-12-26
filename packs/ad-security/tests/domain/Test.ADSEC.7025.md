By default, anyone who can list the contents of a container sees every object in it. When the third character of `dSHeuristics` (`fDoListObject`) is 1, the List Object permission is also checked on each object, so objects can be hidden from people by removing that permission. It is occasionally used to separate tenants in a shared directory, but it makes the directory harder to review: objects, including ones an attacker created, can be hidden from administrators and auditing tools that do not have the right permissions, and it makes every search slower.

The forest-wide `dSHeuristics` value is stored on `CN=Directory Service,CN=Windows NT,CN=Services` in the configuration partition. Each character position controls one behaviour.

#### Remediation action

Unless the directory is deliberately built around hidden objects, set the third character back to 0 (keep the other characters as they are). Review which objects had List Object removed before changing it.

#### Related links

- [Microsoft Learn: dSHeuristics (MS-ADTS 6.1.1.2.4.1.2)](https://learn.microsoft.com/openspecs/windows_protocols/ms-adts/e5899be4-862e-496f-9a38-33950617d2c5)
- [MITRE ATT&CK: Hide Artifacts (T1564)](https://attack.mitre.org/techniques/T1564/)

<!--- Results --->
%TestResult%
