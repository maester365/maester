function Get-MtAdSchemaInventory {
    <#
    .SYNOPSIS
    Projects the schema query result into the inventory used by the native schema checks.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    # Use the same cached subtree query for all three checks. This asks for
    # schema definition metadata only, not attribute values on computer objects.
    $queryResult = Invoke-MtADQuery -NamingContext Schema -Scope Subtree -AsResult -Attributes @(
        'name', 'objectClass', 'whenCreated', 'objectVersion', 'lDAPDisplayName', 'whenChanged', 'objectGUID'
    )
    if ($null -eq $queryResult.Entries) {
        throw 'Active Directory schema object inventory is unavailable.'
    }

    $container = $null
    $objects = @(foreach ($entry in $queryResult.Entries) {
        $attributes = $entry.Attributes
        $item = [pscustomobject]@{
            DistinguishedName = $entry.DistinguishedName
            Name = ($attributes['name'])?[0]
            ObjectClass = $attributes['objectclass']
            WhenCreated = ($attributes['whencreated'])?[0]
            ObjectVersion = ($attributes['objectversion'])?[0]
            LdapDisplayName = ($attributes['ldapdisplayname'])?[0]
            WhenChanged = ($attributes['whenchanged'])?[0]
            ObjectGUID = ($attributes['objectguid'])?[0]
        }
        # A subtree query includes its base entry when it is readable.
        if ($item.DistinguishedName -eq $queryResult.Request.SearchBase) { $container = $item }
        $item
    })

    return [pscustomobject]@{ SchemaObjects = $objects; SchemaContainer = $container }
}
