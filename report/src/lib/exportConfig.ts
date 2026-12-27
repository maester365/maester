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
  DefaultTitle?: string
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
  "DefaultTitle",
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

function stripInternalTestFields(setting: TestSetting): Record<string, unknown> {
  const result: Record<string, unknown> = {}
  for (const [key, value] of Object.entries(setting)) {
    if (key === "DefaultSeverity" || key === "DefaultTitle" || value === undefined) continue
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
  if (cleanedAccounts.length > 0) {
    globalSettings.EmergencyAccessAccounts = cleanedAccounts
  }

  const originalById = new Map<string, TestSetting>()
  for (const item of originalConfig?.TestSettings ?? []) {
    if (item?.Id) originalById.set(item.Id, item)
  }

  const testSettings: Array<Record<string, unknown>> = []
  for (const setting of editedTestSettings) {
    const original = originalById.get(setting.Id)
    const defaultSeverity =
      setting.DefaultSeverity ?? original?.DefaultSeverity ?? original?.Severity
    const defaultTitle =
      setting.DefaultTitle ?? original?.DefaultTitle ?? original?.Title

    const severityDiffers = Boolean(setting.Severity) && setting.Severity !== defaultSeverity
    const titleDiffers = Boolean(setting.Title) && setting.Title !== defaultTitle

    const extraEntries = Object.entries(setting).filter(
      ([key, value]) => !INTERNAL_TEST_SETTING_KEYS.has(key) && value !== undefined
    )

    if (!severityDiffers && !titleDiffers && extraEntries.length === 0) {
      continue
    }

    const entry: Record<string, unknown> = { Id: setting.Id }
    if (titleDiffers) entry.Title = setting.Title
    if (severityDiffers) entry.Severity = setting.Severity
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
