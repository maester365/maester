# Native test replacements

One file per test ID that was replaced by another built-in test (renamed, merged into another test, or moved
to a new requirement). The file name is the old ID with `.txt` added, and the file holds the ID of the test
that took its place, on one line. For example, `CISA.MS.EXO.11.1.txt` contains `CISA.MS.SECURITYSUITE.2.1`.

A test removed with no replacement, because the setting it checked no longer exists, holds the word `retired`
instead (for example `MT.1185.txt`, for the MSOnline PowerShell block). Its 2.x tags stop selecting it, its
legacy ID maps to `retired`, and the website sends its old page to the test catalog.

They are explicit on purpose: a replacement is never inferred, so a test that is deleted by accident still
fails the golden tests.

What reads them:

- `build/golden/Export-MtLegacyTagTable.ps1`: a 2.x tag that selected the old test now selects the new one.
- `build/golden/Export-MtLegacyIdTable.ps1`: the old ID, its 2.x spelling without the `CISA.` prefix and any
  zero-padded spelling (`MS.EXO.09.5`) map to the new ID.
- `build/docs/Export-MtTestCatalogForDocs.ps1`: the website redirects the old test's page.
- `powershell/tests/functions/golden/Golden.Tests.ps1` and
  `powershell/tests/functions/engine/NativeLicenseGates.Tests.ps1`.

One file per ID, rather than one shared list, so that pull requests that each retire different tests don't
conflict with each other.
