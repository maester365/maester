Group Policy Preferences can create scheduled tasks on every computer a GPO applies to, running as SYSTEM or any account, and *immediate* tasks that run once as soon as policy refreshes. They have legitimate uses, but they are also how attackers who can edit a GPO run code across a domain: one immediate task in a GPO linked to the Domain Controllers OU runs on every domain controller within about five minutes.

This check reads the Group Policy Preferences scheduled task settings (`ScheduledTasks.xml`, computer and user side) of every GPO in SYSVOL and lists the tasks they create or update, with the account each runs as and its command. Disabled items and items that delete a task are not listed. It is a review list: each task found is not necessarily a problem. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time. If a GPO's files cannot be read and nothing is found in the others, the result is Investigate, never a pass.

#### Remediation action

1. For each task listed, confirm with the GPO's owner that it is expected and what it runs.
2. Remove tasks nobody can account for, and treat an unexplained immediate task in a GPO that applies to servers or domain controllers as a sign of compromise: find who changed the GPO and when.
3. Make sure the program each task runs is stored where only administrators can change it (see `ADSEC.6007` for scripts).
4. Exclude reviewed tasks with `ADSEC.Exclusions`, by task name or GPO.

#### Related links

- [Microsoft Learn: Configure a scheduled task item](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/cc770904(v=ws.11))
- [MITRE ATT&CK: Scheduled Task/Job: Scheduled Task (T1053.005)](https://attack.mitre.org/techniques/T1053/005/)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)

<!--- Results --->
%TestResult%
