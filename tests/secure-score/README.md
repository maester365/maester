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
(`SecureScoreAction`, with `SecureScorePoints`). The HTML report uses it to link that row and the tests that name the
same action in their `Control`, under **Same check as** and **Also reported as**, the way it links a benchmark shim and
the test it returns. Every row keeps its own result and is counted.

## Layout

- `suite.json` declares the suite (`SecureScore`) and its framework, `secure-score`. It has no `IdPattern`: no test
  belongs to this folder.
- `frameworks/secure-score.json` is the catalogue: one entry per improvement action, with its `Id` (the
  `secureScoreControlProfile` id, `AdminMFAV2`), `Service` (`AzureAD`), `Category` (`Identity`) and `Upstream`
  (`{ "Status": "Current" }`, or `Deprecated` for an action Microsoft has retired). It holds every action Microsoft
  Graph lists, including those no test checks, and never the title or the text of an action.

## Updating the catalogue

A private workflow that the maintainer runs compares the improvement actions Microsoft Graph lists with this
catalogue once a month. When Microsoft adds or retires actions, it opens a pull request here as `maester-bot` with the
updated catalogue, a review entry for each new action and the matching `Control` values. Claude suggests the matches
from the action's remediation text and the code and guide of the tests. A person checks them, as described in
[Reviewing an action](#reviewing-an-action), before the pull request is merged.

To apply a list of changes by hand, save it as `changes.json`, run this, and then review each new action:

```powershell
./build/secure-score/Update-SecureScoreFramework.ps1 -ChangesPath ./changes.json
```

```json
{
  "new": [{ "Id": "exo_example", "Service": "EXO", "Category": "Apps", "Status": "Current" }],
  "retired": []
}
```

This keeps every other action, so an action that Microsoft Graph no longer lists at all is removed by hand.

To rebuild the whole catalogue instead, read it from a tenant.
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

## Reviewing an action

The unit tests fail until every new action has a review entry, in the catalogue's order, in
`build/secure-score/secure-score-crosswalk.json`:

1. Read what the action checks in its own remediation text in the Microsoft Defender portal and in Microsoft's documentation.
2. Find the built-in tests that read the same setting, in every suite.
3. List each one as `Same`, `Broader` or `Narrower`, with the reason. Leave `Tests` empty when no test qualifies.
4. Add `secure-score:<id>` to the `Control` of each `Same` test, and of no other test.

Remove the entry of each action the catalogue no longer has, and run the unit tests. A `Control` that names an action
the catalogue no longer has fails them.

A new test needs the same review from the other side: look in `frameworks/secure-score.json` for the actions on its
setting, and add the test to the entry of each one it checks the same, more strictly or less strictly. Leave out an action the test differs from both ways.
