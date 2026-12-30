---
name: maester-restore-with-ai
description: >-
  Restore Microsoft 365 configuration from a Maester Backup snapshot when Maester has no
  restore recipe for its type, by writing a just-in-time script that puts back only what
  changed. Use when asked to restore, roll back, undo or put back a policy, setting or
  object from a Maester backup, when a Maester restore plan blocks a type because it has
  no recipe, or when asked what changed and to reverse it. Covers finding the object and
  the change with Get-MtBackupObject, Compare-MtBackup and Get-MtBackupAuditHistory,
  reading the catalogue's write API hints, writing and reviewing the script, running it
  with the person's OK, verifying the result and turning it into a recipe.
---

<!-- Generated from .github/skills/maester-restore-with-ai/SKILL.md by build/github/Update-AgentFiles.ps1. Edit that file, then run the script. -->

# Maester Restore With Ai (pointer)

The canonical skill content lives at [`.github/skills/maester-restore-with-ai/SKILL.md`](../../../.github/skills/maester-restore-with-ai/SKILL.md).

**Read that file and follow it.** This pointer exists so Claude Code can suggest the skill when it detects a relevant task. GitHub Copilot reads the canonical file directly, so both tools follow the same instructions.
