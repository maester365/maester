---
title: Pack security
description: What Maester checks before a pack runs, the lock file, the cooldown, the pack policy and the blocklist.
sidebar:
  order: 3
---

# Pack security

Before installing a pack, make sure you trust its publisher. Review the services, network hosts and
Microsoft Graph permissions the pack requests.

A pack runs PowerShell directly in your Maester session, without a sandbox. It can use the session's
connections, read its environment variables and local files, and make network requests. Read-only
Microsoft Graph permissions limit changes through Graph. The pack can still use the rest of the session's access.

Maester scans pack code before installation and checks that the approved files still match before
loading. Your organisation can restrict which packs can run. Results from packs include the pack name
in the report.

## What is checked, and when

| When | Check |
| --- | --- |
| Install | Maester reads the manifest and files and scans PowerShell scripts without running them. Validation errors stop the install. |
| Install | Maester checks the release cooldown, your pack policy and the blocklist where applicable. |
| Install | Maester records the exact versions and fingerprints of pinned modules. |
| Install | If Maester prompts for approval, review the declared access and scan findings. For a High risk pack or a release still in the cooldown, the prompt asks you to type the pack code. |
| Load an installed pack | Before loading code, Maester checks that the pack and its pinned modules match the fingerprints in the lock file. It also checks your pack policy and the blocklist where applicable. |

These checks apply when Maester loads an installed pack, including when you run its tests or use its
connector. To run a pack you are developing, `Invoke-MtTest -Path` uses the local source and skips
the installed-pack checks.

## The lock file

`maester-packs.lock.json` pins each pack to a commit and a fingerprint called a digest. Maester sorts the files
by path, then hashes the paths and their SHA-256 hashes using SHA-256. It leaves out Authenticode signature
blocks so signing a pack does not change its digest. The pack store keeps the files read-only under that
digest. A changed file stops the pack with `PackUnavailable` until
you run `Restore-MtPack` (to get the approved files back) or `Install-MtPack` again (to review the change).

Only a complete signature block of PowerShell comments at the end of a file is left out. Marker text inside
strings, and a trailer that is incomplete or followed by code, stay part of the digest. Pack archives refuse paths
that contain `:` on every platform, so a pack from GitHub can't carry Windows alternate data streams.

Windows alternate data streams on files already on your computer, such as the `Zone.Identifier` mark that
downloads get or the stream Microsoft Defender Endpoint DLP adds, are not part of the digest and don't stop a
pack. PowerShell never runs a stream's content, a pack's code can read one only with a call you can see when you
review it, and only someone who can already change the stored files could add one.

A module that the pack runs in a separate process from your own install (`"Install": "User"`) cannot be pinned:
it counts as High risk, so its code is typed to install it. `AllowExternalEnvironments: false` refuses the pack.

Each module a pack uses is pinned the same way, by the digest of its folder. A module you installed yourself
(used when the pack policy's `AllowExternalEnvironments` is on) is pinned by its digest at approval and needs
approving again when it changes. Whether a module was already installed does not change the pack's risk.

## Cooldown

Maester applies a 72-hour cooldown to GitHub pack content by default. This gives people time to spot
and report problems. Maester measures the age in one of two ways:

- an [immutable release](https://docs.github.com/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases)
  counts from when it was published, because its tag cannot be moved;
- anything else counts from when this computer first saw that commit of that repository, so a tag moved to
  new code starts a new cooldown.

When Maester picks a release for you, it prefers the newest one past the cooldown. If none qualify,
it offers the newest release. Use `-IncludeRecent` to include recent releases in automatic selection.

If Maester prompts you to approve recent content, type the pack code to confirm. For noninteractive
approval of recent content, pass `-IncludeRecent` and the appropriate `-AcceptRisk` value.
`PackPolicy.CooldownHours` can extend the cooldown. Values below 72 hours leave the default in place.

## Pack policy

The `PackPolicy` section of `maester-config.json`, the `MAESTER_PACK_POLICY` environment variable (a path to a
JSON file) and a machine file (`%ProgramData%\Maester\pack-policy.json` or `/etc/maester/pack-policy.json`) are
combined. Most settings use the strictest value.

For `TrustedSources`, Maester combines entries from the environment policy and the machine policy.
If either provides a nonempty list, the combined list replaces the project list in
`maester-config.json`. Omitted, null, or empty lists leave the project list in use.
Maester drops empty strings from the combined list. A list containing only an empty string
still replaces the project list with an empty list.

| Setting | Effect |
| --- | --- |
| `MaximumRisk` | `Low`, `Medium` or `High`: the highest risk a pack may have. |
| `AllowedPublishers` | Only packs from these GitHub owners. An empty list denies all non-built-in packs; an omitted or `null` value adds no restriction. |
| `TrustedSources` | When `AllowUnlisted` is `false`, a pack must match a trusted GitHub source (`github.com/owner/repo`) or digest. |
| `AllowUnlisted` | `false` requires a match in `TrustedSources`. |
| `RequireBadge` | Maester reads this setting but does not currently enforce it. |
| `AllowExternalEnvironments` | `false`: a pack may use only modules that Maester saved. |
| `AllowedRuntimes` | The pack runtimes allowed. |
| `CooldownHours` | The cooldown, in hours. |
| `RequireFreshBlocklist` | See [Blocklist](#blocklist). |

Packs that ship with Maester skip the pack policy and blocklist checks when they load.

## Blocklist

Maester 3.0.0 ships without a trusted blocklist signing key, so it skips the blocklist check by default.
On that default installation, enabling `RequireFreshBlocklist` stops pack installs and loads that
reach the check. Strict enforcement requires a trusted signing key and a fresh, verified list.

When Maester has a trusted signing key, it verifies the signature and expiry and rejects a list
with a serial number lower than the last one it accepted. It tries to refresh the list when the
next check finds that the cached copy is at least an hour old or has expired.

If the refresh fails, the default policy warns and uses a verified, unexpired cached copy if
one is available. Otherwise, it warns and continues without checking the pack against a list.
Set `RequireFreshBlocklist` to `true` to stop installs and loads that need the check whenever
Maester cannot use a fresh, verified list.

A blocking entry stops installation with an error. When loading an installed pack, Maester skips
it with the reason code `PackBlocked`. A warning-only entry shows an advisory and lets the
operation continue. Once Maester accepts a signed list that lifts the block, the installed pack
can pass this check without an update. It still has to pass the other load checks.

## Repairing stored packs

`Restore-MtPack` and reinstalling replace a stored pack whose files changed. The new files and the copy made of
them must both match the approved digest before the old copy is removed, so a failed download or a copy that
doesn't match leaves the stored pack as it was, and `Restore-MtPack` reports that pack as failed.

## Reporting a pack

Report a malicious or vulnerable pack to the Maester maintainers through
[GitHub security advisories](https://github.com/maester365/maester/security/advisories/new).
