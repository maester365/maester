function Get-AdsecSchemaGuidMap {
    <#
    .SYNOPSIS
    Returns the GUIDs that ACEs refer to, mapped to names: schema classes and attributes (schemaIDGUID),
    and extended rights, validated writes and property sets (rightsGuid).

    .DESCRIPTION
    The result has two hashtables:
    - ByGuid: lower-case GUID string -> object with Name and Kind (Class, Attribute, ExtendedRight,
      ValidatedWrite or PropertySet);
    - ByName: name (lDAPDisplayName, or the cn of an extended right) -> Guid, compared without case.

    Read once per connection from the schema and configuration naming contexts, then cached.
    #>
    [CmdletBinding()]
    param()

    $cache = Get-AdsecSessionCache
    if ($cache.ContainsKey('SchemaGuidMap')) { return $cache['SchemaGuidMap'] }

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return $null }

    $byGuid = @{}
    $byName = @{}

    $schemaObjects = Invoke-AdsecLdapSearch -BaseDN $context.SchemaNamingContext -Scope OneLevel `
        -Filter '(|(objectClass=attributeSchema)(objectClass=classSchema))' -Attributes 'lDAPDisplayName', 'schemaIDGUID', 'objectClass', 'attributeSecurityGUID'
    foreach ($item in $schemaObjects) {
        $guid = ConvertTo-AdsecGuid -Value $item.schemaIDGUID
        if ($null -eq $guid -or -not $item.lDAPDisplayName) { continue }
        $kind = if (@($item.objectClass) -contains 'classSchema') { 'Class' } else { 'Attribute' }
        # attributeSecurityGUID names the property set an attribute belongs to, if any.
        $set = if ($item.attributeSecurityGUID) { ConvertTo-AdsecGuid -Value $item.attributeSecurityGUID }
        $byGuid[$guid.ToString()] = [pscustomobject]@{ Name = [string]$item.lDAPDisplayName; Kind = $kind; PropertySet = $set }
        $byName[[string]$item.lDAPDisplayName] = $guid
    }

    $rights = Invoke-AdsecLdapSearch -BaseDN "CN=Extended-Rights,$($context.ConfigurationNamingContext)" -Scope OneLevel `
        -Filter '(objectClass=controlAccessRight)' -Attributes 'cn', 'rightsGuid', 'validAccesses'
    foreach ($item in $rights) {
        $guid = ConvertTo-AdsecGuid -Value $item.rightsGuid
        if ($null -eq $guid -or -not $item.cn) { continue }
        # validAccesses: 0x100 control access (extended right), 0x8 validated write, 0x30 property set (read/write).
        $valid = [int]$item.validAccesses
        $kind = if ($valid -band 0x100) { 'ExtendedRight' } elseif ($valid -band 0x8) { 'ValidatedWrite' } else { 'PropertySet' }
        $byGuid[$guid.ToString()] = [pscustomobject]@{ Name = [string]$item.cn; Kind = $kind; PropertySet = $null }
        $byName[[string]$item.cn] = $guid
    }

    $map = [pscustomobject]@{ ByGuid = $byGuid; ByName = $byName }
    $cache['SchemaGuidMap'] = $map
    return $map
}
