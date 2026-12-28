import assert from "node:assert/strict"
import { test } from "node:test"
import { buildExportConfig, type MaesterConfigLike, type TestSetting } from "./exportConfig.ts"

const accounts = [{ Type: "User" as const, UserPrincipalName: "breakglass@contoso.com" }]

const rows: TestSetting[] = [
  { Id: "CONTOSO.1", Title: "Custom, severity set", Severity: "Critical", SeverityFromConfig: true },
  { Id: "CONTOSO.2", Title: "Custom, not configured", Severity: "Low", SeverityFromConfig: false },
  { Id: "MT.1001", Title: "Built-in, not configured", Severity: "Medium", DefaultSeverity: "Medium", SeverityFromConfig: false },
  { Id: "MT.1002", Title: "Built-in, severity set", Severity: "High", DefaultSeverity: "Medium", SeverityFromConfig: true },
  // The recommendation's own title and severity, not the family's.
  { Id: "MT.1024.userRiskPolicy", Title: "Protect all users with a user risk policy", Severity: "High", DefaultSeverity: "Medium", SeverityFromConfig: false },
  // Set to the family's default over the recommendation's own High.
  { Id: "MT.1024.signinRiskPolicy", Title: "Protect all users with a sign-in risk policy", Severity: "Medium", DefaultSeverity: "Medium", SeverityFromConfig: true },
]

const config: MaesterConfigLike = {
  GlobalSettings: { EmergencyAccessAccounts: accounts, GitHubOrganization: "" },
  TestSettings: rows,
}

const edit = (id: string, change: Partial<TestSetting>) =>
  rows.map(row => (row.Id === id ? { ...row, ...change } : row))
const exportedRow = (result: Record<string, unknown>, id: string) =>
  ((result.TestSettings ?? []) as TestSetting[]).find(row => row.Id === id)

test("exports the severities the config set, and nothing Maester generated", () => {
  assert.deepEqual(buildExportConfig(config, accounts, rows), {
    GlobalSettings: { EmergencyAccessAccounts: accounts },
    TestSettings: [
      { Id: "CONTOSO.1", Severity: "Critical" },
      { Id: "MT.1002", Severity: "High" },
      { Id: "MT.1024.signinRiskPolicy", Severity: "Medium" },
    ],
  })
})

test("exports a severity set back to its default, so that it replaces a lower layer's value", () => {
  const result = buildExportConfig(config, accounts, edit("MT.1002", { Severity: "Medium" }))
  assert.deepEqual(exportedRow(result, "MT.1002"), { Id: "MT.1002", Severity: "Medium" })
})

test("exports only the edited key of a test", () => {
  const title = buildExportConfig(config, accounts, edit("MT.1024.userRiskPolicy", { Title: "My title" }))
  assert.deepEqual(exportedRow(title, "MT.1024.userRiskPolicy"), { Id: "MT.1024.userRiskPolicy", Title: "My title" })
  const severity = buildExportConfig(config, accounts, edit("CONTOSO.2", { Severity: "High" }))
  assert.deepEqual(exportedRow(severity, "CONTOSO.2"), { Id: "CONTOSO.2", Severity: "High" })
})

test("exports an empty list when the last emergency account was removed", () => {
  assert.deepEqual(buildExportConfig(config, [], rows).GlobalSettings, { EmergencyAccessAccounts: [] })
  assert.equal(buildExportConfig({ GlobalSettings: { EmergencyAccessAccounts: [] } }, [], []).GlobalSettings, undefined)
})

test("keeps the other keys the user set", () => {
  const result = buildExportConfig(config, accounts, edit("MT.1001", { Enabled: false }))
  assert.deepEqual(exportedRow(result, "MT.1001"), { Id: "MT.1001", Enabled: false })
})

test("reads an older report, which does not say what the config set", () => {
  const older: TestSetting[] = [
    { Id: "CONTOSO.1", Title: "Custom", Severity: "Critical" },
    { Id: "MT.1001", Title: "Default", Severity: "Medium", DefaultSeverity: "Medium" },
    { Id: "MT.1002", Title: "Changed", Severity: "High", DefaultSeverity: "Medium" },
  ]
  assert.deepEqual(buildExportConfig({ TestSettings: older }, [], older), {
    TestSettings: [
      { Id: "CONTOSO.1", Severity: "Critical" },
      { Id: "MT.1002", Severity: "High" },
    ],
  })
})

test("leaves the report's own fields out of the full export", () => {
  const result = buildExportConfig(config, accounts, rows, "full")
  assert.deepEqual(exportedRow(result, "MT.1001"), { Id: "MT.1001", Title: "Built-in, not configured", Severity: "Medium" })
  assert.equal((result.TestSettings as unknown[]).length, rows.length)
})
