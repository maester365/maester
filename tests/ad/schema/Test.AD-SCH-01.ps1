function Test-MtAdSchemaModificationYearCount {
    <#
    .SYNOPSIS
    Reports when the visible Active Directory schema objects were created.

    .DESCRIPTION
    Combines the creation-year count and details formerly reported by AD-SCH-01
    and AD-SCH-02. Groups visible schema objects by whenCreated and counts objects
    without a usable date separately. The result is Investigate: creation dates
    can be correlated with upgrade or rollout records, but do not show later edits.

    .EXAMPLE
    Invoke-Maester -TestId AD-SCH-01

    After connecting to Active Directory over LDAPS or StartTLS, shows schema creation-year counts and object details.

    .LINK
    https://maester.dev/docs/tests/AD-SCH-01
    #>
    [MaesterTest(
        Id = 'AD-SCH-01',
        Title = 'Schema creation years and objects should be investigated',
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

    $objects = @($state.SchemaObjects)
    # Keep undated objects in the total without assigning them to a year.
    $datedObjects = @($objects | Where-Object { $_.WhenCreated -is [datetime] })
    $years = @($datedObjects | Group-Object { $_.WhenCreated.Year } | Sort-Object Name)
    $undated = $objects.Count - $datedObjects.Count
    $result = "Visible schema objects: $($objects.Count). Creation years: $($years.Count). $undated schema object(s) without a creation date are excluded from the year breakdown. Creation dates do not show subsequent edits."
    if ($years.Count -gt 0) {
        $result += "`n`n| Year | Object count |`n| --- | --- |`n"
        foreach ($year in $years) {
            $result += "| $($year.Name) | $($year.Count) |`n"
        }
        $result += "`n| Year | Object name | Distinguished name |`n| --- | --- | --- |`n"
        foreach ($object in ($datedObjects | Sort-Object WhenCreated, Name)) {
            $name = Get-MtSafeMarkdown -Text $object.Name
            $dn = Get-MtSafeMarkdown -Text $object.DistinguishedName
            $result += "| $($object.WhenCreated.Year) | $name | $dn |`n"
        }
    }

    Add-MtTestResultDetail -Result $result -Investigate
    return $true
}
