> [!IMPORTANT]
> **Code freeze for Maester 3.0:** from 7 November 2026 we will only merge bug fixes while we get ready to release Maester 3.0 next week. New features and new tests opened after that will be reviewed after the release.

<!-- 
Thank you; we really appreciate your contributions! 🤗 We will try to review your pull request as soon as possible. Please make sure that the pull request is limited to one type of change (docs, feature, fix, etc.) and keep it as focused as possible. You can always create multiple focused PRs instead of opening a huge one.
-->

<!--
Maester 3.0: checks are native tests (Test.<ID>.ps1 + Test.<ID>.md) and files follow the repository layout in
https://maester.dev/docs/next/contributing#repository-layout. ./powershell/tests/pester.ps1 checks both.
-->

## 📑 Description
<!-- Add a brief description of the PR, what it does, and how it works. If this pull request closes an issue, please mention the issue number below.
-->

Closes # <!-- Issue # here -->

## ✅ Checks
<!-- Make sure your PR passes the CI checks and do check the following fields as needed:
-->
- [ ] My pull request adheres to the code style of this project.
- [ ] My code requires changes to the documentation.
- [ ] I have updated the documentation as required.
- [ ] The build and unit tests pass after running `/powershell/tests/pester.ps1` locally.
- [ ] Every new test that reads Microsoft Graph ships with mock data: Graph fixtures in a scenario where it passes and one where it fails, listed in their `scenario.json` expectations ([Mock data and offline testing](https://maester.dev/docs/writing-tests/graph-fixtures)). Tests that read only other services are exempt for now.
- [ ] For a bug fix: a regression fixture reproduces the bug and failed before the fix.

## ℹ️ Additional Information
<!-- Any additional information like breaking changes, dependencies added, screenshots, comparisons between new and old behavior, etc.
-->

---

## How to Contribute

🏗️ Read our full [contributing guide](https://maester.dev/docs/contributing) for the Maester project.  
🧪 We also have additional instructions and a checklist for [creating tests](https://maester.dev/docs/contributing#checklist-for-writing-good-tests).  

Join us at the Maester repository [discussions](https://github.com/maester365/maester/discussions) or [Entra Discord](https://discord.maester.dev/) for more help and conversations!  
While you wait for a review, why not spread some Maester love on social media? Thank you! 💖
