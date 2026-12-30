Conditional Access tells Exchange Online when to apply restrictions to an Outlook on the web session. Exchange uses the mailbox policy to decide what users can do. With `ConditionalAccessPolicy` set to `Off`, the session control alone does not restrict attachment downloads.

`ReadOnly` lets users preview supported attachments in the browser but prevents local downloads and offline access on unmanaged devices. `ReadOnlyPlusAttachmentsBlocked` also blocks attachment previews. These restrictions do not block inline images.

The check compares enabled Conditional Access policies for Exchange browser sessions with the default Outlook on the web mailbox policy. A policy that requires a compliant or Microsoft Entra hybrid joined device for all those sessions already prevents access from unmanaged devices. The check reports scope limits and flags custom policies set to `Off` for review. It does not look up individual mailbox assignments.

#### Remediation action

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), go to **Entra ID** > **Conditional Access** > **Policies**. Review existing policies before creating one. Select the intended users, exclude emergency access accounts, target **Office 365** or **Office 365 Exchange Online**, and include browser sessions. Under **Session**, select **Use app enforced restrictions**. Start a new policy in **Report-only** mode.
2. In Exchange Online PowerShell, review the default policy and any custom policies.

   ```powershell
   Get-OwaMailboxPolicy | Format-Table Name, IsDefault, ConditionalAccessPolicy
   ```

3. Confirm which mailboxes use each policy and plan a pilot. To limit downloads on the default policy, run the following command after confirming the intended default. Keep `ReadOnlyPlusAttachmentsBlocked` if it is already set. The change also affects users already covered by Conditional Access policies, and it can take up to 60 minutes. Until then, downloads can still work.

   ```powershell
   $default = @(Get-OwaMailboxPolicy | Where-Object IsDefault)
   if ($default.Count -ne 1) { throw 'Expected one default mailbox policy.' }
   if ($default[0].ConditionalAccessPolicy -eq 'Off') {
       Set-OwaMailboxPolicy -Identity $default[0].Identity -ConditionalAccessPolicy ReadOnly
   }
   ```

4. Review the report-only results, then turn the Conditional Access policy **On** for the pilot. Report-only mode does not enforce restrictions. Wait an hour after changing the mailbox policy, then sign in again to test. Test an attachment on a managed and an unmanaged device before expanding the rollout. Review any custom policies used by those users before changing them.

#### Related links

- [Use app enforced restrictions for unmanaged devices](https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-app-enforced-restrictions)
- [Get-OwaMailboxPolicy](https://learn.microsoft.com/powershell/module/exchangepowershell/get-owamailboxpolicy)
- [Set-OwaMailboxPolicy and ConditionalAccessPolicy](https://learn.microsoft.com/powershell/module/exchangepowershell/set-owamailboxpolicy#-conditionalaccesspolicy)

<!--- Results --->
%TestResult%
