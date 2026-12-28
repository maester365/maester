function Test-MtAdSchemaVersionEntryCount {
    <#
    .SYNOPSIS
    Reports the Active Directory schema version and lists visible class definitions.

    .DESCRIPTION
    Combines the version and inventory formerly reported by AD-SCH-03 and
    AD-SCH-04. Maps the schema container's objectVersion to a Windows Server
    release where known, includes available container metadata, and lists all
    visible classSchema definitions. The result is Investigate: objectVersion
    does not identify a functional level or the operating system of each DC.

    .EXAMPLE
    Invoke-Maester -TestId AD-SCH-03

    After connecting to Active Directory over LDAPS or StartTLS, shows the schema revision and all visible class definitions.

    .LINK
    https://maester.dev/docs/tests/AD-SCH-03
    #>
    [MaesterTest(
        Id = 'AD-SCH-03',
        Title = 'Schema version and class definitions should be investigated',
        Product = 'ad',
        Feature = 'schema',
        Area = 'infrastructure',
        ResourceType = 'Tenant',
        Severity = 'Info',
        Mitre = 'None',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:Schema/*:ReadProperty',
        Author = 'soulemike'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $state = Get-MtAdSchemaInventory
    $container = $state.SchemaContainer
    if ($null -eq $container.ObjectVersion) {
        throw 'Active Directory schema version is unavailable.'
    }

    # These labels describe schema revisions, not domain controller OS versions.
    $version = [int]$container.ObjectVersion
    $release = switch ($version) {
        13 { 'Windows 2000' }
        30 { 'Windows Server 2003' }
        31 { 'Windows Server 2003 R2' }
        44 { 'Windows Server 2008' }
        47 { 'Windows Server 2008 R2' }
        56 { 'Windows Server 2012' }
        69 { 'Windows Server 2012 R2' }
        87 { 'Windows Server 2016' }
        88 { 'Windows Server 2019/2022' }
        { $_ -in 89, 90 } { 'Windows Server 2025 (intermediate schema revision)' }
        91 { 'Windows Server 2025' }
        default { 'Unmapped schema version' }
    }
    $objects = @($state.SchemaObjects)
    # The subtree also contains attribute definitions and the schema container.
    $classes = @($objects | Where-Object { $_.ObjectClass -contains 'classSchema' } | Sort-Object Name, DistinguishedName)
    $attributeCount = @($objects | Where-Object { $_.ObjectClass -contains 'attributeSchema' }).Count
    $context = Get-MtSafeMarkdown -Text $container.DistinguishedName
    $result = "Schema version does not establish the domain or forest functional level.`n`n| Property | Value |`n| --- | --- |`n"
    $result += "| Schema version | $version |`n| Corresponding Windows Server release | $release |`n| Schema naming context | $context |`n"
    if ($container.WhenCreated) { $result += "| Schema created | $($container.WhenCreated) |`n" }
    if ($container.WhenChanged) { $result += "| Schema container last modified | $($container.WhenChanged) |`n" }
    if ($container.ObjectGUID) { $result += "| Schema container GUID | $($container.ObjectGUID) |`n" }
    $result += "| Total visible schema objects | $($objects.Count) |`n| Visible class definitions | $($classes.Count) |`n| Visible attribute definitions | $attributeCount |`n"

    if ($classes.Count -gt 0) {
        $result += "`n| Class name | LDAP display name | Distinguished name |`n| --- | --- | --- |`n"
        foreach ($class in $classes) {
            $name = Get-MtSafeMarkdown -Text $class.Name
            $ldapName = Get-MtSafeMarkdown -Text $class.LdapDisplayName
            $dn = Get-MtSafeMarkdown -Text $class.DistinguishedName
            $result += "| $name | $ldapName | $dn |`n"
        }
    } else {
        $result += "`nNo class definitions were visible. Verify schema read access on the queried domain controller."
    }

    Add-MtTestResultDetail -Result $result -Investigate
    return $true
}
