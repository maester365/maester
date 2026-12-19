function Get-MtLdapSchemaObject {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [System.DirectoryServices.Protocols.LdapConnection] $Connection,

        [Parameter(Mandatory)]
        [string] $SchemaNamingContext
    )

    $entries = @(Invoke-MtLdapSearch -Connection $Connection -SearchBase $SchemaNamingContext -Scope Subtree -Filter '(objectClass=*)' -Attributes @(
        'distinguishedName', 'name', 'objectClass', 'whenCreated', 'objectVersion', 'lDAPDisplayName', 'whenChanged', 'objectGUID'
    ))
    return @($entries | ForEach-Object {
        [PSCustomObject]@{
            DistinguishedName = [string]$_.DistinguishedName
            Name = [string]$_.name
            ObjectClass = @($_.objectClass | Where-Object { $null -ne $_ })
            WhenCreated = $_.whenCreated
            ObjectVersion = $_.objectVersion
            LdapDisplayName = $_.lDAPDisplayName
            WhenChanged = $_.whenChanged
            ObjectGUID = $_.objectGUID
        }
    })
}
