---
title: Pack security
description: What Maester checks before a pack runs, the lock file, the cooldown, the pack policy and the blocklist.
sidebar:
  order: 3
---

# Pack security

Review the publisher and the access a pack declares before you install it. A pack runs PowerShell in your
Maester session and can use the connections, environment and files available to that session. Maester does
not sandbox pack code. Read-only Microsoft Graph permissions limit changes through Graph. Pack code can
still read local files or make network requests.

Maester scans the code before installation, checks that the approved files still match before loading, and
lets your organisation restrict which packs can run. Reports label each pack result with its pack.

## What is checked, and when

| When | Check |
| --- | --- |
| Install | The pack is read without running any of it: manifest, every file, and an AST scan of every script. Errors stop the install. |
| Install | Maester applies the cooldown, pack policy and applicable blocklist checks. |
| Install | Its modules are saved at their exact versions into the pack store, and the digest of each module folder is recorded. |
| Install | You approve the prompt. A High risk pack, or one newer than the cooldown, needs its code typed. |
| Every load | The stored files match the digest in the lock file, the policy still allows the pack, the pack passes any applicable blocklist check, and pinned modules still match their digests. Only then is any file loaded. |

Every path that loads pack code goes through that last check: `Invoke-Maester`, `Invoke-MtTest`,
`Connect-Maester`, `Disconnect-Maester`, `Test-MtConnection` and `Get-MtTenantContext`.

## The lock file

`maester-packs.lock.json` pins each pack to a commit and a digest: SHA-256 over the sorted list of every file's
path and SHA-256, with Authenticode signature blocks left out so that signing a pack does not change it. The pack
store keeps the files read-only under that digest. A changed file stops the pack with `PackUnavailable` until
you run `Restore-MtPack` (to get the approved files back) or `Install-MtPack` again (to review the change).

Only a complete signature block of PowerShell comments at the end of a file is left out. Marker text inside
strings, and a trailer that is incomplete or followed by code, stay part of the digest. Pack archives refuse paths
that contain `:` on every platform, so a pack from GitHub can't carry Windows alternate data streams.

Windows alternate data streams on files already on your computer, such as the `Zone.Identifier` mark that
downloads get or the stream Microsoft Defender Endpoint DLP adds, are not part of the digest and don't stop a
pack. PowerShell never runs a stream's content, a pack's code can read one only with a call you can see when you
review it, and only someone who can already change the stored files could add one.

A module that the pack runs in a separate process from your own install (`"Install": "User"`) cannot be pinned:
it is shown as High risk, and `AllowExternalEnvironments: false` refuses the pack.

Each module a pack uses is pinned the same way, by the digest of its folder. A module you installed yourself
(used when the pack policy's `AllowExternalEnvironments` is on) is pinned by its digest at approval, raises the
pack to High risk, and needs approving again when it changes.

## Cooldown

A new release is not installed until it is 72 hours old, so a compromised release has time to be noticed and
blocked. The age comes from the content, never from a date a publisher can set:

- an [immutable release](https://docs.github.com/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases)
  counts from when it was published, because its tag cannot be moved;
- anything else counts from when this computer first saw that commit of that repository, so a tag moved to
  new code starts a new cooldown.

`-IncludeRecent` installs a newer release; at a console you also type the pack's code. `PackPolicy.CooldownHours`
changes the length.

## Pack policy

The `PackPolicy` section of `maester-config.json`, the `MAESTER_PACK_POLICY` environment variable (a path to a
JSON file) and a machine file (`%ProgramData%\Maester\pack-policy.json` or `/etc/maester/pack-policy.json`) are
combined, and the strictest value of each setting wins:

| Setting | Effect |
| --- | --- |
| `MaximumRisk` | `Low`, `Medium` or `High`: the highest risk a pack may have. |
| `AllowedPublishers` | Only packs from these GitHub owners. An empty list denies all non-built-in packs; an omitted or `null` value adds no restriction. |
| `TrustedSources` | Only packs from these sources (`owner/repo`). |
| `AllowUnlisted` | `false`: only packs listed in the Maester Packs index. |
| `RequireBadge` | Only packs with this index badge. |
| `AllowExternalEnvironments` | `false`: a pack may use only modules that Maester saved. |
| `AllowedRuntimes` | The pack runtimes allowed. |
| `CooldownHours` | The cooldown, in hours. |
| `RequireFreshBlocklist` | `true`: an install or load that reaches the blocklist check stops if Maester cannot use a verified, fresh list. |

Packs that ship with Maester are always allowed.

## Blocklist

Maester 3.0.0 ships without a trusted blocklist signing key. The published feed is unsigned and empty.
Default clients skip enforcement. If you enable `RequireFreshBlocklist`, an install or load that reaches
this check stops when Maester cannot use a verified, fresh list.

When a trusted key is configured, Maester accepts only a list with a valid ECDSA P-256 signature, a serial
at least as high as the last one seen, and an expiry date that has not passed. Maester refreshes the list
after an hour. If the refresh fails, default policy can reuse an unexpired verified list with a warning.
Strict policy requires a fresh list. Reading the cache does not restart the hour.

A blocking entry stops installation or loading (`PackBlocked`). A warning entry alone allows the pack to
run and shows an advisory. If Maester accepts a newer signed list that no longer blocks an installed pack,
the pack can pass this check without an update. All other checks still apply.

## Repairing stored packs

`Restore-MtPack` and reinstalling replace a stored pack whose files changed. The new files and the copy made of
them must both match the approved digest before the old copy is removed, so a failed download or a copy that
doesn't match leaves the stored pack as it was, and `Restore-MtPack` reports that pack as failed.

## Reporting a pack

Report a malicious or vulnerable pack to the Maester maintainers through
[GitHub security advisories](https://github.com/maester365/maester/security/advisories/new).
