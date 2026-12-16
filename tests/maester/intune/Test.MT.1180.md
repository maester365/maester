Ensure at least one Intune App Control for Business policy has **Managed Installer** enabled.

When Managed Installer is enabled in an App Control for Business policy, applications deployed through Intune (or SCCM) are automatically trusted and allowed to run without needing explicit allow rules in the code integrity policy. This dramatically simplifies App Control deployment in enterprise environments.

**Without Managed Installer:**

- Every application must have an explicit allow rule in the App Control policy
- Line-of-business (LOB) apps deployed via Intune may be blocked unexpectedly
- Help desk tickets increase due to false positives from legitimate software being blocked
- IT teams must maintain complex allow lists that change with every app update

**With Managed Installer:**

- Apps deployed through Intune are automatically whitelisted at install time
- Only user-installed, sideloaded, or internet-downloaded apps are subject to policy restrictions
- Reduces false positives while maintaining security against unauthorized software
- Simplifies ongoing policy maintenance

The test passes if **at least one App Control for Business policy is in Enforce mode** (audit mode disabled) **AND** has **Trust apps from managed installer** enabled **AND** has an active control (built-in controls selected OR an uploaded XML base policy). For an uploaded XML, managed installer and audit mode are its `Enabled:Managed Installer` and `Enabled:Audit Mode` rule options. Managed Installer enabled on an audit-only App Control, or on an uploaded XML that is empty, unreadable or a supplemental policy, does not actively trust deployed apps because the underlying App Control policy is not blocking anything. This mirrors the active-control gate used by MT.1179.

#### Remediation action

1. Navigate to [Microsoft Intune admin center](https://intune.microsoft.com).
2. Go to **Endpoint security** > **Application control**.
3. Edit an existing App Control for Business policy (or create a new one).
4. Under **App Control for Business**:
   - Set **Trust apps from managed installer** to **Enabled**.
   - Ensure the policy provides an active control by selecting **Built-in controls** (recommended) or, if you upload a policy XML, that it is a base policy with the `Enabled:Managed Installer` rule option and without `Enabled:Audit Mode`.
5. Under **Audit only**, set the toggle to **Disabled** (or omit the setting) so the policy runs in **Enforce** mode. Managed Installer on an audit-only policy does not actively trust deployed apps.
6. Save and assign the policy to your device groups.

> **Note:** Managed Installer works by tagging files written by the Intune Management Extension (IME) process. The App Control policy then trusts any file that was installed by a tagged managed installer process. This is transparent to end users.

#### Related links

- [Microsoft Intune - Application Control](https://intune.microsoft.com/#view/Microsoft_Intune_Workflows/SecurityManagementMenu/~/applicationControl)
- [Microsoft Learn - Configure Managed Installer in Intune](https://learn.microsoft.com/mem/intune/protect/endpoint-security-app-control-policy)
- [Microsoft Learn - Automatically allow apps deployed by a managed installer](https://learn.microsoft.com/windows/security/application-security/application-control/app-control-for-business/design/configure-appcontrol-managed-installer)
- [Microsoft Learn - App Control for Business overview](https://learn.microsoft.com/windows/security/application-security/application-control/app-control-for-business/appcontrol)

<!--- Results --->
%TestResult%
