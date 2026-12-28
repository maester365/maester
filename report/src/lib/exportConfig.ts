export interface EmergencyAccessAccount {
  Type: "User" | "Group"
  Id?: string
  UserPrincipalName?: string
}

export interface TestSetting {
  Id: string
  Severity: string
  Title: string
  DefaultSeverity?: string
  /** Whether the run's config set Severity. Missing in reports made before Maester recorded it. */
  SeverityFromConfig?: boolean
  [key: string]: unknown
}

export interface MaesterConfigLike {
  GlobalSettings?: Record<string, unknown> & {
    EmergencyAccessAccounts?: EmergencyAccessAccount[]
  }
  TestSettings?: TestSetting[]
  [key: string]: unknown
}

export type ExportMode = "diff" | "full"

const INTERNAL_TEST_SETTING_KEYS = new Set([
  "Id",
  "Title",
  "Severity",
  "DefaultSeverity",
  "SeverityFromConfig",
])

export function cleanEmergencyAccounts(
  accounts: EmergencyAccessAccount[]
): EmergencyAccessAccount[] {
  return accounts
    .filter(account => Boolean(account.Id?.trim() || account.UserPrincipalName?.trim()))
    .map(account => {
      const cleaned: EmergencyAccessAccount = { Type: account.Type }
      if (account.Id?.trim()) cleaned.Id = account.Id.trim()
      if (account.UserPrincipalName?.trim()) cleaned.UserPrincipalName = account.UserPrincipalName.trim()
      return cleaned
    })
}

function isNonDefaultGlobalValue(value: unknown): boolean {
  if (value === null || value === undefined) return false
  if (typeof value === "string") return value.trim().length > 0
  if (Array.isArray(value)) return value.length > 0
  if (typeof value === "object") return Object.keys(value as Record<string, unknown>).length > 0
  return true
}

/** Whether the run's config set this severity, so that leaving it out of the export would lose it. */
function isSeverityFromConfig(original: TestSetting): boolean {
  if (typeof original.SeverityFromConfig === "boolean") return original.SeverityFromConfig
  // An older report: without a default to compare with, keep the severity instead of dropping it silently.
  return !original.DefaultSeverity || original.Severity !== original.DefaultSeverity
}

function stripInternalTestFields(setting: TestSetting): Record<string, unknown> {
  const result: Record<string, unknown> = {}
  for (const [key, value] of Object.entries(setting)) {
    if (key === "DefaultSeverity" || key === "SeverityFromConfig" || value === undefined) continue
    result[key] = value
  }
  return result
}

export function buildExportConfig(
  originalConfig: MaesterConfigLike | null | undefined,
  editedEmergencyAccounts: EmergencyAccessAccount[],
  editedTestSettings: TestSetting[],
  mode: ExportMode = "diff"
): Record<string, unknown> {
  const cleanedAccounts = cleanEmergencyAccounts(editedEmergencyAccounts)

  if (mode === "full") {
    return {
      GlobalSettings: {
        ...(originalConfig?.GlobalSettings ?? {}),
        EmergencyAccessAccounts: cleanedAccounts,
      },
      TestSettings: editedTestSettings.map(stripInternalTestFields),
    }
  }

  const globalSettings: Record<string, unknown> = {}
  for (const [key, value] of Object.entries(originalConfig?.GlobalSettings ?? {})) {
    if (key === "EmergencyAccessAccounts") continue
    if (isNonDefaultGlobalValue(value)) {
      globalSettings[key] = value
    }
  }
  // An empty list clears the accounts of a lower config layer. Leaving it out would bring them back.
  const hadAccounts = (originalConfig?.GlobalSettings?.EmergencyAccessAccounts ?? []).length > 0
  if (cleanedAccounts.length > 0 || hadAccounts) {
    globalSettings.EmergencyAccessAccounts = cleanedAccounts
  }

  const originalById = new Map<string, TestSetting>()
  for (const item of originalConfig?.TestSettings ?? []) {
    if (item?.Id) originalById.set(item.Id, item)
  }

  const testSettings: Array<Record<string, unknown>> = []
  for (const setting of editedTestSettings) {
    const original = originalById.get(setting.Id)
    // An edit is exported even when it returns to the default, because it replaces a lower layer's value.
    const severityChanged =
      Boolean(setting.Severity) &&
      (!original || setting.Severity !== original.Severity || isSeverityFromConfig(original))
    // Maester generates the titles of family tests, so only a title edited on the page is a change.
    const titleChanged = Boolean(setting.Title) && setting.Title !== original?.Title

    const extraEntries = Object.entries(setting).filter(
      ([key, value]) => !INTERNAL_TEST_SETTING_KEYS.has(key) && value !== undefined
    )

    if (!severityChanged && !titleChanged && extraEntries.length === 0) {
      continue
    }

    const entry: Record<string, unknown> = { Id: setting.Id }
    if (titleChanged) entry.Title = setting.Title
    if (severityChanged) entry.Severity = setting.Severity
    for (const [key, value] of extraEntries) {
      entry[key] = value
    }
    testSettings.push(entry)
  }

  const exported: Record<string, unknown> = {}
  if (Object.keys(globalSettings).length > 0) {
    exported.GlobalSettings = globalSettings
  }
  if (testSettings.length > 0) {
    exported.TestSettings = testSettings
  }
  return exported
}
