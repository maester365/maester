function Test-MtExoPermissionCoverage {
    <#
    .SYNOPSIS
    Returns whether a mailbox permission an app holds gives at least the access of another mailbox permission.

    .DESCRIPTION
    A grant covers a permission when it is the same permission, or a broader one that includes its access, such as
    Mail.ReadWrite for Mail.Read. Test-MtExoAppRbacOverlap uses this to find a tenant-wide Microsoft Entra ID grant
    that undoes a scoped RBAC for Applications assignment.

    .PARAMETER Grant
    The permission the app holds, for example Mail.ReadWrite.

    .PARAMETER Permission
    The permission to compare it with, for example Mail.Read.

    .EXAMPLE
    Test-MtExoPermissionCoverage -Grant 'Mail.ReadWrite' -Permission 'Mail.Read'

    Returns $true, because Mail.ReadWrite includes the access of Mail.Read.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string] $Grant,

        [Parameter(Mandatory)]
        [string] $Permission
    )

    # Permissions that include the access of another permission, so a grant of the broader one also gives the narrower one.
    $includedPermissions = @{
        'Mail.ReadWrite'              = @('Mail.Read', 'Mail.ReadBasic')
        'Mail.Read'                   = @('Mail.ReadBasic')
        'Mail.ReadBasic.All'          = @('Mail.ReadBasic')
        'MailboxSettings.ReadWrite'   = @('MailboxSettings.Read')
        'Calendars.ReadWrite'         = @('Calendars.Read')
        'Contacts.ReadWrite'          = @('Contacts.Read')
        'MailboxFolder.ReadWrite.All' = @('MailboxFolder.Read.All')
        'MailboxItem.ReadWrite.All'   = @('MailboxItem.Read.All')
        'MailboxConfigItem.ReadWrite' = @('MailboxConfigItem.Read')
    }

    return $Grant -eq $Permission -or $Permission -in @($includedPermissions[$Grant])
}
