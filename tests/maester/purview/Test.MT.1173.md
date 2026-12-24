This test checks whether an enforced Microsoft Purview policy publishes at least one file-scoped sensitivity label to users or groups. A targeted publication is sufficient. The test checks the configured audience. It does not verify delivery to individual users or whether Microsoft 365 Copilot inherits a label.

A policy must be in `Enforce` mode and enabled when the service exposes `Enabled`. The test matches label IDs across the full label inventory. If a policy lists only technical names, each name must resolve to one label ID. Display names can be shared or renamed and are never used to match labels.

The report lists the configured audiences of policies that publish file-scoped labels.

- **All users** requires an explicit all-users target with no exclusions or administrative unit restrictions.
- **Selected users or groups** means the policy targets specific recipients.
- **Restricted** means the policy has exclusions or an administrative unit scope.
- **Restrictions not verified** means the policy has an all-users target but the service did not expose all the restriction fields.

If no publication can be confirmed and a label reference or its audience cannot be resolved, the result is **Investigate**. A policy without any targets does not count as a publication. A policy for email alone cannot establish the audience of a file label.

#### Remediation action

1. Open [Information Protection in Microsoft Purview](https://purview.microsoft.com/informationprotection/labels).
2. Create or edit a sensitivity label and select **Files** in its scope.
3. In **Label policies**, publish that label to the intended users or groups. Check exclusions and administrative units on that policy.
4. Verify the label identity and the policy configuration in Security & Compliance PowerShell.

   ```powershell
   Get-Label | Format-Table Name, Guid, ImmutableId, ContentType
   Get-LabelPolicy | Where-Object { $_.Mode -eq 'Enforce' } |
       Format-List Name, Enabled, Labels, ScopedLabels, ExchangeLocation, ExchangeLocationException, ModernGroupLocation, ModernGroupLocationException, PolicyRBACScopes
   ```

#### Related links

- [Create and publish sensitivity labels](https://learn.microsoft.com/purview/create-sensitivity-labels)
- [How label policies work](https://learn.microsoft.com/purview/sensitivity-labels#what-label-policies-can-do)
- [Administrative units for labeling policies](https://learn.microsoft.com/purview/get-started-with-sensitivity-labels#support-for-administrative-units)

<!--- Results --->
%TestResult%
