import assert from "node:assert/strict";
import test from "node:test";
import { buildAiPrompt, buildPs1, emptyState, exampleState, NEW, validateParameters } from "./generate.js";

const data = {
  suites: [
    { id: "AD", folder: "tests/ad", productFolders: [] },
    { id: "Maester", folder: "tests/maester", productFolders: ["entra"] },
  ],
  settings: [],
};

const adState = { ...emptyState, suite: "AD", product: "ad", services: ["ActiveDirectory"], id: "AD-USER-01", title: "Example AD requirement" };

test("built-in AD prompts prefer the public query layer and preserve opt-in migration", () => {
  const prompt = buildAiPrompt(adState, data, "Verify the AD requirement.");
  for (const name of ["New-MtADQuery", "Invoke-MtADQuery", "ConvertTo-MtLdapFilterValue"]) assert.ok(prompt.includes(name));
  assert.ok(prompt.includes("website/docs/advanced/ad-query-collection.md"));
  assert.ok(prompt.includes("Service = 'ActiveDirectory'"));
  assert.ok(prompt.includes("Existing collectors are unchanged"));
  assert.ok(prompt.includes("Do not clear, refresh or bypass"));
  assert.ok(!prompt.includes("$settings = Invoke-MtGraphRequest"));
  assert.match(prompt, /\nActive Directory data access:\n[\s\S]*\nSteps:\n/);
});

test("custom AD prompts link the published guide and use exported query commands", () => {
  const prompt = buildAiPrompt({ ...adState, mode: "custom", id: "CT.AD.1" }, data, "Verify my AD rule.");
  assert.ok(prompt.includes("https://maester.dev/docs/advanced/ad-query-collection.md"));
  assert.ok(prompt.includes("Use only commands the Maester module exports"));
  assert.ok(prompt.includes("array-valued Attributes"));
  assert.ok(!prompt.includes("$settings = Invoke-MtGraphRequest"));
  const [guidance, steps] = prompt.split("\nSteps:\n");
  for (const text of ["New-MtADQuery", "Invoke-MtADQuery", "ConvertTo-MtLdapFilterValue"]) {
    assert.ok(guidance.includes(text), `${text} must appear before Steps`);
  }
  assert.match(steps, /^2\. [^\n]*Invoke-MtGraphRequest and Add-MtTestResultDetail; for Active Directory LDAP, use New-MtADQuery, Invoke-MtADQuery and ConvertTo-MtLdapFilterValue/m);
  assert.match(steps, /Do not invent Graph endpoints or property names, or LDAP attribute names, filters or schema conversions/);
});

test("an explicit AD service enables query guidance for a custom product", () => {
  const state = { ...adState, mode: "custom", product: NEW, newProduct: { key: "contoso", name: "Contoso" } };
  assert.ok(buildAiPrompt(state, data, "Check AD.").includes("Active Directory data access:"));
});

test("AD scaffolds remain unfinished instead of treating a non-null collection as a pass", () => {
  const code = buildPs1(adState, data);
  assert.match(code, /\.SYNOPSIS\n    Example AD requirement\n\n    \.DESCRIPTION[\s\S]*\[MaesterTest\([\s\S]*Service = 'ActiveDirectory'[\s\S]*param\(\)[\s\S]*# For LDAP checks/);
  assert.match(code, /^\s*# \$query = New-MtADQuery/m);
  assert.match(code, /^\s*# \$settings = @\(Invoke-MtADQuery -Query \$query\)/m);
  assert.ok(code.includes("Check for entries and required attributes"));
  assert.ok(code.includes("throw 'Implement the test-specific LDAP query"));
  assert.ok(!code.includes("$passed = $null -ne $settings"));
  assert.match(code, /throw 'Implement the test-specific LDAP query and pass\/fail condition before running this scaffold\.'\n}\n$/);
});

test("non-AD prompts and scaffolds retain their Graph guidance", () => {
  const code = buildPs1(exampleState, data);
  const prompt = buildAiPrompt(exampleState, data, "Check Conditional Access.");
  assert.ok(code.includes("$settings = Invoke-MtGraphRequest -RelativeUri 'policies/authorizationPolicy'"));
  assert.ok(code.includes("$passed = $null -ne $settings"));
  assert.match(code, /\n    return \$passed\n}\n$/);
  assert.ok(!prompt.includes("Active Directory data access:"));
  assert.ok(!prompt.includes("New-MtADQuery"));
});

test("an explicitly offline AD test is not instructed to connect for LDAP", () => {
  const prompt = buildAiPrompt({ ...adState, serviceNone: true, services: [] }, data, "Check an offline file.");
  assert.ok(!prompt.includes("Active Directory data access:"));
});

test("an AD product classification does not override a different service", () => {
  const state = { ...adState, services: ["Graph"] };
  assert.ok(!buildAiPrompt(state, data, "Check Graph data.").includes("Active Directory data access:"));
  assert.ok(buildPs1(state, data).includes("$settings = Invoke-MtGraphRequest"));
});

test("a list of exceptions is named Excluded or Allowed", () => {
  const errorsFor = (name) => {
    const errors = [];
    const parameter = { name, type: "string[]", description: "Reviewed groups.", setting: "", defaultValue: "", kind: "", choices: "", minimum: "", maximum: "" };
    validateParameters({ mode: "custom", parameters: [parameter] }, { ...data, parameterNames: [] }, (_field, level, text) => level === "error" && errors.push(text));
    return errors;
  };
  assert.match(errorsFor("ApprovedGroups").join(), /Excluded .* or Allowed/);
  assert.deepEqual(errorsFor("AllowedGroups"), []);
});
