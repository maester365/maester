function Get-MtEmergencyAccessUser {
    <#
    .SYNOPSIS
        Returns the emergency access (break-glass) users, with the members of configured groups.

    .DESCRIPTION
        Resolves the entries of the EmergencyAccessAccounts setting with Get-MtEmergencyAccessAccount and
        returns one object with id and userPrincipalName per user. A group entry gives its users, including
        those of nested groups. Returns nothing when no accounts are passed.

    .EXAMPLE
        Get-MtEmergencyAccessUser -Account (Get-MtSetting -Name EmergencyAccessAccounts)

        Returns the configured emergency access users.
    #>
    [CmdletBinding()]
    param (
        # The entries of the EmergencyAccessAccounts setting: objects with Id or UserPrincipalName, and Type.
        [Parameter()] [AllowNull()] [AllowEmptyCollection()] [object[]] $Account = @()
    )

    $users = foreach ($entry in Get-MtEmergencyAccessAccount -Account $Account) {
        if ($entry.Type -eq 'group') {
            Get-MtGroupMember -GroupId $entry.ObjectId -Recursive | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.user' }
        } else {
            Invoke-MtGraphRequest -RelativeUri "users/$($entry.ObjectId)" -Select id, userPrincipalName
        }
    }

    $users | Sort-Object -Property userPrincipalName -Unique
}
