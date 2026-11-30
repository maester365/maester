<!-- Review draft for packs.maester.cloud/security. The index site's source is not in this repository. -->

# How packs are checked

A pack is PowerShell code from its publisher. It can use the connections, files, and environment available to your Maester session. Maester is not a sandbox. Review the publisher and declared access before installing.

### Install

The index and `Install-MtPack` read the manifest and files, then scan every script. Listing or installing does not run pack code. GitHub pack installs have a 72-hour cooldown by default. You can explicitly approve a pack before its cooldown ends.

### Load

Maester checks stored pack files and pinned modules against their recorded checksums before each load. If they change, the pack stops until you restore the approved content or review and install the change.

### Blocklist status

Maester 3.0.0 has no trusted key for the blocklist feed. The feed is unsigned and empty, so default clients skip it. If `RequireFreshBlocklist` is enabled, any install or load that reaches this check stops when Maester cannot verify a list.

If signed checks are enabled in a future release, a matching hard-block entry stops installation or loading. A `Warn` match alone allows the pack to run with an advisory. A signed update that no longer blocks an installed pack lets it pass this check again after Maester accepts the list. No pack update is needed; other checks still apply.

### Policy

Administrators can cap risk, allow selected GitHub owners or repositories, and require Maester-pinned modules.

### Results

Each result names its pack, keeping pack checks separate from built-in checks.

## Limits

Risk labels summarize scan results, not safety. A Low-risk pack can still read local files or send data over the network. Read-only Microsoft Graph permissions limit Graph changes, not local or network access. Stars and installs do not change risk labels or badges.

[Browse packs](https://packs.maester.cloud/) · [Read the full security model](https://maester.dev/docs/next/packs/security) · [Report a malicious or vulnerable pack](https://github.com/maester365/maester/security/advisories/new)

---

## Editorial note (not page copy)

This blocklist status was checked on 30 Nov 2026 against the [Maester 3.0.0 trust file](https://github.com/maester365/maester/blob/c176c6631ed37fcd3bfbc8ae2182d45a05888a3c/powershell/assets/MaesterPackTrust.json) and [live feed](https://packs.maester.cloud/blocklist.json). Recheck both before publishing for a later release. The current security page links to security advisories for malicious or vulnerable packs, but does not document a separate false-positive appeal process.
