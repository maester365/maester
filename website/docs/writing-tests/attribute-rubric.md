---
title: Attribute rubric
description: How to choose the classification, priority and mapping attributes of a Maester test, and how those choices are checked.
sidebar:
  order: 2
---

# Attribute rubric

Every test shipped with Maester declares what it is about, how urgent a failure is and which attack techniques
it addresses. This page is the rule book for those values. Unit tests check what can be checked mechanically, and
a review step checks the judgement calls against this page. A custom test may use the same attributes; the rules
apply to it only if you want them to.

The [test builder](/test-builder) lets you pick the values with this guidance beside each field and
shows the code as you go.

| Question | Attributes | Required for built-in tests |
| --- | --- | --- |
| What is it about? | `Product`, `RelatedProduct`, `Feature`, `Area`, `ResourceType` | All except `RelatedProduct` |
| What do I fix first? | `Severity`, `UserImpact`, `ImplementationCost` | `Severity` always. The other two unless `Severity` is `Info` |
| What does it map to? | `Mitre`, `Control` | `Mitre` (technique IDs or `None`) |
| Is it current? | `Lifecycle`, `ReplacedBy` | No. `Lifecycle` defaults to `Stable` |

The allowed keys for `Product`, `Feature`, `Area` and `ResourceType` are in
[`powershell/assets/MaesterTaxonomy.psd1`](https://github.com/maester365/maester/blob/main/powershell/assets/MaesterTaxonomy.psd1).
Add a key there in the same pull request as the first test that needs it.

## Rate the test, not your tenant

Rate every value for a typical organization that fails the test, using the fix the test's own Markdown file
recommends. Do not rate for the best case, the worst case or one tenant you know. When two values fit, choose the
lower one for `Severity`, `UserImpact` and `ImplementationCost`. A reader should be able to see the reason for
each value in the test's description and remediation text.

## Product

The product where the fix is made. One value.

- Use the product whose admin surface holds the setting, not every product the test reads from.
- Tests in a product folder (`tests/maester/entra`, `tests/cisa/exchange`) use that folder's product.
- A product the test only reads from, or a licence it needs, is not a second product. `Service` and `License`
  already say that.

## RelatedProduct

Other products the test also checks or depends on. Optional list, never the same key as `Product`.

- Add one when an admin of that product would expect to find the test under it. An Exchange Online test about an
  anti-phishing policy that is managed in the Defender portal has `RelatedProduct = 'defender'`.
- Add one when the fix is made in that product's portal although the test lives in another product's folder.
- Do not add a product only because its API is called.

## Feature

The part of the product the test is about. One key from the product's `Features` list.

- Choose the feature whose settings page or object type the remediation sends the admin to.
- When a test spans two features, choose the one that fails most directly. A Conditional Access policy that
  requires a compliant device is `conditional-access`, not `devices`.
- Tests that check the same thing get the same feature, whatever folder or suite they are in.
- A feature that would hold one test only is usually too narrow. Prefer an existing feature.

## Area

The security theme, whatever the product. One key.

| Key | Use it for |
| --- | --- |
| `authentication` | How an identity proves who it is: MFA, authentication methods, passwords, legacy protocols, Kerberos and NTLM hardening, session and token lifetime. |
| `privileged-access` | Administrative roles and accounts: who holds them, just-in-time elevation, emergency access, admin tiering, delegated admin rights. |
| `access-control` | Who may reach which resource under which conditions: device, location and risk conditions, permissions on objects, user defaults. |
| `applications` | App registrations, service principals and their credentials, consent and API permissions, OAuth apps, add-ins, connectors. |
| `external-access` | Guests, cross-tenant access, federation and trusts, external sharing and external communication. |
| `devices` | Device compliance, enrollment and configuration, endpoint protection, device identity. |
| `email-protection` | Anti-phishing, anti-spam and anti-malware, Safe Links and Safe Attachments, SPF, DKIM and DMARC, mail flow rules, meeting and messaging protections. |
| `data-protection` | Data loss prevention, sensitivity labels, encryption, retention, backup. |
| `logging-and-detection` | Audit logs, diagnostic settings, alert policies, sensors and the health of detection tooling. |
| `identity-lifecycle` | Stale and dormant accounts, ownership, access reviews, entitlement management, group membership hygiene. |
| `infrastructure` | The directory and platform itself: domain controllers, DNS, replication, sites, schema, Group Policy health, protocol hardening, subscriptions, tenant-wide platform settings. |
| `engineering-systems` | DevOps organizations, repositories, pipelines, build identities, the software supply chain. |
| `ai` | AI agents and copilots: who can use and share them, how they authenticate, what data and tools they reach. |

When more than one area fits, choose by what the control is for, in this order:

1. It protects administrators or admin rights: `privileged-access`.
2. It decides how sign-in is proven: `authentication`.
3. It is about an application, service principal or agent as the subject: `applications`, or `ai` for agents.
4. It is about people or data outside the organization: `external-access`.
5. Otherwise the area that names the mechanism: `access-control`, `devices`, `email-protection`,
   `data-protection`, `logging-and-detection`, `identity-lifecycle`, `engineering-systems`, `infrastructure`.

A product never decides the area on its own. An Azure DevOps test about who is a Project Collection Administrator
is `privileged-access`, not `engineering-systems`.

Inventory and health tests with no security theme of their own are `infrastructure`. When no area fits, choose
the closest and say so in the pull request, so the list can be reviewed.

## ResourceType

What a failing result points at. One key.

- `Tenant` when the test evaluates one tenant-, organization-, forest- or domain-wide setting. The result is
  about the environment.
- `Tenant` when the test checks that at least one policy of a kind exists, even when it lists the policies that
  satisfy it. A failing result has nothing to list.
- `Tenant` when the test evaluates the single default or global policy of a kind, because there is one of it and
  it applies to everyone.
- Otherwise the kind of object a failing result lists or counts: `User`, `Application`, `Device`,
  `ConditionalAccessPolicy`, `GroupPolicy`, `UserFlow` and so on. A test that evaluates every policy and lists the ones that
  fail uses the policy type.
- A test that counts objects for review (an inventory test) uses the type it counts. When no key names that kind
  of object and it is a one-off, use `Tenant`.
- A family test, which yields one result per instance, uses the type of the instance.

## Severity

The risk to the organization while the test fails. Not the effort to fix it and not the disruption of fixing it.

| Value | A failing result means |
| --- | --- |
| `Critical` | An attacker with no special position can take over the tenant, the domain or a privileged identity, or a secret is already exposed. Directly exploitable and wide in reach. |
| `High` | A primary control is missing or weakened for many users or for privileged identities, and common techniques such as phishing, password spray or consent phishing are enough to use it. |
| `Medium` | A defence-in-depth control is missing, or the exposure is limited to a few objects or one workload, or using it needs another weakness first. |
| `Low` | Hardening or hygiene with a small security effect on its own. |
| `Info` | The test reports a fact for review and makes no risk judgement. Info tests are left out of scores. |

Decide in this order:

1. **Reach.** Privileged identities or the whole tenant move the value up. A single workload or a few objects
   move it down.
2. **Directness.** Usable from the internet or by any signed-in user moves it up. Needing an earlier compromise
   moves it down. A password taken by phishing, spray or stuffing is not an earlier compromise: those are the
   common techniques `High` already assumes.
3. **Role of the control.** The main control for a threat rates higher than a second layer behind another control.

`Critical` is rare. If the description cannot say in one sentence how an attacker gets from the failing state to
admin rights or exposed secrets, the value is `High` or lower. A benchmark's own wording does not set the value:
a SHALL policy can be `Medium`.

Five cases come up often:

- **A test that passes whenever its data can be read** is `Info`, whatever the data is about. If the fact
  deserves a severity, the test should fail on it.
- **A failure that is only an outage or untidiness**, such as replication health, an expiring token or an unused
  object, is `Low`. It is `Medium` or higher only when the outage switches off a security control, and then it is
  rated as the loss of that control.
- **Alerts and notifications** are a second layer behind the control they watch, so they are `Medium` at most.
- **The same check in two suites** gets the same value in both. Usually the second is a shim that returns the
  first test's result and declares all of its values; see
  [Tests that another suite already has](./index.mdx#tests-that-another-suite-already-has).
- **The main control against an attack that starts from a stolen password** is `High`. A second layer behind
  that control is `Medium`. Number matching against MFA fatigue is `High`; showing the app name and location in
  the prompt is `Medium`.

Anchors from existing tests:

| Test | Value | Why |
| --- | --- | --- |
| No Group Policy object contains a `cpassword` | `Critical` | Any domain user can read and decrypt the stored password. |
| No domain admin account has a service principal name | `Critical` | Any domain user can request a ticket and crack an admin password offline. |
| Legacy authentication is blocked | `High` | Password spray bypasses MFA for every user. |
| Number matching is required for Authenticator push notifications | `High` | MFA fatigue works against any user once a password is phished. |
| Authenticator shows the app name and location | `Medium` | A second layer behind number matching. |
| Users cannot register applications | `Medium` | Needs a signed-in user and a further step to cause harm. |
| MailTips are enabled for end users | `Low` | A small aid against mis-sent mail. |
| Disabled user count should be retrievable | `Info` | Inventory for review. |
| [EIDSCA.AP14 — users may read other users](/docs/tests/EIDSCA.AP14) | `Info` | Disabling `allowedToReadOtherUsers` is not itself a security finding. Review the restriction because it can disrupt collaboration, user lookup and default features. |

Microsoft's [Zero Trust Assessment](https://github.com/microsoft/zerotrustassessment) rates many of the same
Microsoft Entra and Intune settings. Where it has a test for the same setting, compare your value with its risk
level and give the reason in the pull request if the two differ.

## UserImpact

How much the recommended fix disrupts end users. Administrators and the owners of applications are not end
users here. Developers are the end users of Azure DevOps and GitHub.

| Value | Applying the fix |
| --- | --- |
| `Low` | End users notice nothing, or only administrators are affected. |
| `Medium` | Some users change how they work or meet a new prompt: a group loses a capability, users register a method once, a legacy client stops working for a subset. |
| `High` | Most users change a daily habit, or a mistake locks people out or stops mail or an app for many. Needs communication and a staged rollout. |

Omit `UserImpact` when `Severity` is `Info`.

## ImplementationCost

How much administrator work the recommended fix takes.

| Value | The fix is |
| --- | --- |
| `Low` | One setting or one policy in one portal. Under an hour, with no dependency on another team, a licence purchase or a rollout. |
| `Medium` | Several steps: a policy that needs exclusions and a pilot, clean-up of a handful of objects, coordination with one other team. Hours to a few days. |
| `High` | A project: new licences, infrastructure or process, a migration of users or apps, or clean-up across many objects. Weeks or more. |

Clean-up that one administrator can finish alone in a sitting is `Low`. Clean-up that needs the owner of each
object is `Medium`. Turning on a plan that is billed by use is `Medium`: the click is easy, the budget approval is
not. Count the work of the fix, including exclusions and rollout, but not the time to decide.

Omit `ImplementationCost` when `Severity` is `Info`.

## Mitre

The MITRE ATT&CK techniques that the checked control prevents or detects. A list of technique IDs, or `None`.

- IDs only, in the form `T1110` or `T1110.003`. Tactic names are looked up from the pinned ATT&CK release
  (`powershell/assets/MaesterAttackTechniques.json`) and are never typed.
- Use a sub-technique when the control addresses only that sub-technique. When three or more sub-techniques of
  one technique apply, list the technique instead. Do not list a technique together with one of its own
  sub-techniques.
- List a technique only if the test's description explains, or plainly implies, how the control stops or reveals
  it. At most five.
- A test that implements a benchmark which publishes a mapping, such as CISA SCuBA, starts from that mapping and
  then applies these rules. An ID the pinned release has retired is replaced by its successor in that release,
  found by name.
- The description means the comment-based help and the Markdown file together.
- Use `None` for a test with no attacker behaviour behind it, such as replication health or an inventory count.
  An inventory test lists a technique only when the fact it reports is itself the precondition of that technique,
  such as accounts that do not require Kerberos pre-authentication.
- A retired or unknown ID fails the unit tests.

## Control

Requirements of frameworks the test implements or supports, written `<framework-key>:<requirement-id>`, for
example `cis-m365:5.1.5.1`, `cisa-scuba:MS.AAD.3.1` or `nist-800-53-r5:IA-2(1)`. Optional list. Any test can use
it: one shipped with Maester or one of your own.

- `Control` is the only way a test is mapped to a framework. A CIS test carries `Control = 'cis-m365:5.1.5.1'` and
  a CISA test carries `Control = 'cisa-scuba:MS.AAD.3.1'` and an ASD test `Control = 'essential-eight:ISM-1504'`.
  Every test in `tests/cis`, `tests/cisa`, `tests/asd` and `tests/disa` must name a requirement of its suite's framework. The unit
  tests check this.
- The first value that names a requirement in a framework file becomes the `Benchmark` of the result. Put the
  requirement the test is written for first, and any other requirement it supports after it.
- Use the same attribute for a test that exists for its own reasons and also supports a requirement: a Maester
  test that checks the setting a CISA policy asks for, or a CIS test that also supports a NIST control.
- When the key is a framework shipped with Maester (`cis-m365`, `cis-github`, `cisa-scuba`, `essential-eight`, `ism`, the DISA STIGs and `secure-score`), the requirement must
  exist in that framework's file. If it is new, add it to the file with its facts; a new Secure Score action comes
  from refreshing `secure-score.json` with its generator instead, as
  [`tests/secure-score/README.md`](https://github.com/maester365/maester/blob/main/tests/secure-score/README.md#updating-the-catalogue)
  describes. The module build and the unit tests fail otherwise.
- Do not repeat the `Related` controls of a requirement. The framework file lists them and Maester adds them to
  the result.
- List a requirement only when a passing result is evidence for it. A test that checks one part of a requirement
  may list it; a test that is merely on the same topic may not.
- A Microsoft Secure Score improvement action (`secure-score:<id>`, the IDs in
  `tests/secure-score/frameworks/secure-score.json`) is stricter: list it only when the test checks everything the
  action checks, no more and no less, and record the review in `build/secure-score/secure-score-crosswalk.json`. A
  framework view shows a requirement as met when its tests pass, so a test that checks part of an action would make
  a gap in Microsoft's own score look closed.

A reference says the test supports the requirement. It never says the organization complies with it.

### NIST SP 800-53

A test may list the NIST SP 800-53 Rev. 5 controls its setting implements, as `nist-800-53-r5:<control>`.

- Use an ID from the pinned list, [`powershell/assets/MaesterNistControls.json`](https://github.com/maester365/maester/blob/main/powershell/assets/MaesterNistControls.json):
  a base control (`AC-2`) or an enhancement (`IA-2(1)`). The unit tests reject anything else.
- List a control only when a passing result is direct evidence that it is implemented for what the test checks.
- Prefer the enhancement when the test checks exactly what it says: MFA for privileged accounts is `IA-2(1)`.
  Do not list a base control together with one of its own enhancements.
- At most three, best fit first. Never the policy-and-procedures controls (`AC-1`, `IA-1` and so on).
- A test that only reports a count, or checks health, licensing or tidiness, lists none, unless the count is
  itself what a control asks to be tracked: dormant accounts for `AC-2(3)`.
- A test that implements a CISA SCuBA policy does not list NIST controls. CISA publishes that mapping, the
  framework file carries it as `Related`, and the result gets it from there.

## Lifecycle and ReplacedBy

- `Preview`: new and still changing. Not run unless previews are included.
- `Stable`: the default.
- `Deprecated`: kept so history stays readable. Give `ReplacedBy` when another test took its place.

## Tag

`Tag` holds labels the owner of a test folder finds useful. It is not part of Maester's taxonomy.

- Built-in tests do not carry tags for product, feature, area, suite, benchmark, licence, severity or their own ID.
  Each of those has an attribute or is derived.
- A custom test may tag freely.

## Parameter names

A parameter's name is what an administrator types in `TestSettings` and reads in `Get-MtTest` and the results, so
every parameter of a test shipped with Maester follows one convention. A name belongs to its own test: two tests
may use one name for two different things, and nothing links them unless both bind the same setting. Still, a
name says what is measured, so a reader never has to open the test to learn what a value means.

| Kind of value | Name | Examples |
| --- | --- | --- |
| Upper or lower limit | `Maximum` or `Minimum`, what is measured, then the unit | `MaximumInactiveDays`, `MinimumPasswordLength`, `MaximumIdleTimeoutMinutes` |
| Other number of days, hours or minutes | What it is, then the unit | `ExpiringWithinDays`, `EvaluationPeriodDays` |
| List | Its role, then a plural noun | `ExcludedGroups`, `AllowedForwardingDomains`, `ParkedDomains` |
| Switch | What turning it on does; off by default | `Strict`, `AllDevices`, `SkipHybridJoinCheck` |
| Choice | A noun for what is chosen, with a `ValidateSet` | `PolicyFiltering`, `ComplianceLogic` |

- PascalCase. Spell out `Maximum` and `Minimum`, never `Max` or `Min`.
- A unit is a plain suffix: `Days`, `Hours`, `Minutes`, `Seconds`. Not `InDays`.
- A `string[]` or `object[]` name is plural.
- A list that exempts objects or permits values starts with one of two words:
  - `Excluded`: objects an administrator has reviewed and wants the check to ignore, such as
    `ExcludedServicePrincipals`.
  - `Allowed`: values the organisation permits, so finding one is not a problem, such as
    `AllowedForwardingDomains`.

  Do not use `Accepted`, `Approved`, `Ignored` or `Permitted`.
- Say what is measured. `MaximumInactiveDays`, not `ThresholdDays`; `MaximumValidationAgeDays`, not
  `StaleThresholdDays`.
- Reuse an established name for the same idea. If other tests already call it `MaximumInactiveDays`, a new test
  that counts days without a sign-in does not call it `DormantDays`.
- When you rename a parameter, keep its old name as an alias, such as `[Alias('ApprovedGroups')]`, so that existing
  configurations keep working.
- Do not use the names of PowerShell common parameters (`Force`, `Confirm`, `WhatIf`, `PassThru`).

### Parameters bound to a setting

A fact about the tenant or a choice the organisation makes once, such as its parked domains or its emergency
access accounts, is a setting in `GlobalSettings`. A test receives it as a parameter bound to that setting:

```powershell
param(
    # Domains that never send email.
    [MaesterParameter(Setting = 'ParkedDomains')]
    [string[]] $ParkedDomains = @()
)
```

- Bind a parameter only when the value means the same thing to every test that binds it, and the organisation
  sets it once. A value a benchmark sets, such as a lockout threshold, is never bound: each benchmark test keeps
  its own default.
- A test never calls `Get-MtSetting` for such a value. The engine binds it, so `Get-MtTest` and the results show
  it and a `TestSettings` row can override it.
- A setting is named after what it holds, never after a test or a suite. It is registered in
  `powershell/assets/MaesterSettings.psd1` with its type, default, allowed values and, for a list of objects,
  the properties of an item; a pack names its own settings `Namespace.Key` and declares them under `Settings`
  in its `maester-pack.json`.
- The parameter's type, default and `ValidateSet` are those of the setting. The config is checked against the
  registry once before a run, so a test must not accept or default to anything else.
- Pass the value to the helpers that need it. A helper never reads a setting that tests bind, or it would ignore
  the value the test was given.
- A shim declares each bound parameter of the test it calls and passes it on. The engine binds the parameters of
  the test it runs, the shim; the function the shim calls is an ordinary call.
- A connection or transport setting that a connect command or a data helper needs, such as `GitHubOrganization`
  or `XspmExternalDataUris`, is not a test input and is read with `Get-MtSetting`. It is still registered, and
  the engine records the read on the result of the test that caused it (`SettingsRead`).

## How the rubric is enforced

1. **Unit tests** (`powershell/tests/general/NativeTestAttributes.Tests.ps1` and
   `powershell/tests/general/TestParameterNames.Tests.ps1`) fail when a built-in test misses a
   required attribute, uses a key that is not in the taxonomy, pairs a feature with the wrong product, lists a
   retired ATT&CK technique, carries a taxonomy tag, names a requirement that a shipped framework file does not
   have, or is a CIS or CISA test without a `Control` for its own framework. They also fail on a parameter name
   that breaks a mechanical rule of [Parameter names](#parameter-names): not PascalCase, `Max` or `Min`, a unit
   with `In`, a singular list, a common parameter's name, one name with two types, or a bound parameter whose default or
   allowed values differ from its setting. And they fail when a built-in test calls `Get-MtSetting`, a helper
   reads a setting that tests bind, the module or a shipped pack reads a setting that is not declared, or a shim
   does not pass on a bound parameter of the test it calls (`powershell/tests/general/TestShims.Tests.ps1`).
2. **Attribute review** runs on every pull request that adds a test or changes one of these attributes. A
   reviewer model reads the test, its Markdown file and this page, and fails the check when a value does not fit
   the rubric, with the value it expected and the reason. It also sees the attributes of the other tests with the
   same product and feature. It fails a test whose area, resource type or severity differs from the same check in
   another suite, and whose user impact or implementation cost differs when both plainly recommend the same fix.
   MITRE techniques and related products are not compared. It also reviews the names of a new, renamed or
   rebound parameter against [Parameter names](#parameter-names) and the names other tests already use. A
   maintainer can overrule it.
3. **Reviewers**, human or agent, apply the same page. See `AGENTS.md`.
