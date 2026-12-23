# Microsoft Secure Score

This folder holds no tests. It holds the catalogue of
[Microsoft Secure Score](https://learn.microsoft.com/defender-xdr/microsoft-secure-score) improvement actions, so
that a Maester test that checks everything an improvement action checks, no more and no less, can say so in its
attribute:

```powershell
Control = ('cis-m365:6.3.1', 'secure-score:exo_outlookaddins')
```

A test names an action only when it checks exactly what the action checks; a test on the same topic that checks
more or less does not. `build/secure-score/secure-score-crosswalk.json` records the review behind the mapping: for
every action, the built-in tests that check it the same (`Same`), more strictly (`Broader`) or less strictly
(`Narrower`), with the reason; tests on the same topic that differ both ways are not listed. `powershell/tests/general/SecureScoreCrosswalk.Tests.ps1` fails
when an action has no entry there or when a test's `Control` and the review disagree. MT.1024 names the action of
an Entra recommendation in that instance's `Control`.

MT.1264 reports Microsoft's own result for each action and names the action in its row's `Fields`
(`SecureScoreAction`, with `SecureScorePoints`). When a test that names the same action in its `Control` passes or
fails in the same run, the pages of the HTML report count that test's result and show the MT.1264 row as covered,
so one gap is not counted twice. The JSON result, the report's pass-rate trend and its Print, Excel and Markdown
exports keep every row's own result.

## Layout

- `suite.json` declares the suite (`SecureScore`) and its framework, `secure-score`. It has no `IdPattern`: no test
  belongs to this folder.
- `frameworks/secure-score.json` is the catalogue: one entry per improvement action, with its `Id` (the
  `secureScoreControlProfile` id, `AdminMFAV2`), `Service` (`AzureAD`), `Category` (`Identity`) and `Upstream`
  (`{ "Status": "Current" }`, or `Deprecated` for an action Microsoft has retired). It holds every action Microsoft
  Graph lists, including those no test checks, and never the title or the text of an action.

## Updating the catalogue

`build/secure-score/Update-SecureScoreFramework.ps1` reads the improvement actions from Microsoft Graph
(`GET /security/secureScoreControlProfiles`, permission `SecurityEvents.Read.All`) and rewrites the file and the
version in `suite.json`:

```powershell
Connect-MgGraph -Scopes SecurityEvents.Read.All
./build/secure-score/Update-SecureScoreFramework.ps1
```

Microsoft documents that Secure Score shows the improvement actions of the products the tenant has a license for,
every action of such a product whatever the edition. Run the script in a tenant licensed for the products the
catalogue covers, or actions that tests name can drop out of the list.

Then add a review entry in `build/secure-score/secure-score-crosswalk.json` for each new action, remove the entry
of each action the list no longer has, and run the unit tests. A `Control` that names an action the new list no
longer has fails them.
