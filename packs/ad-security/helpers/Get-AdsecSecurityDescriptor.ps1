function Get-AdsecSecurityDescriptor {
    <#
    .SYNOPSIS
    Reads an object's owner and DACL and returns them as a parsed descriptor with a flat list of ACEs.

    .DESCRIPTION
    Uses System.Security.AccessControl.RawSecurityDescriptor, which needs Windows (it throws PlatformNotSupportedException elsewhere). Each ACE in
    the result has: Sid, AceQualifier (AccessAllowed or AccessDenied), AccessMask, ObjectType and
    InheritedObjectType (GUIDs, empty when absent), IsInherited, InheritOnly and InheritanceFlags.

    Returns $null when the object or its descriptor cannot be read, which a check must report as
    Investigate, never as a pass.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ParameterSetName = 'DN')]
        [string] $DistinguishedName,

        # Raw nTSecurityDescriptor bytes already read by a search.
        [Parameter(Mandatory, ParameterSetName = 'Bytes')]
        [byte[]] $Bytes
    )

    if ($PSCmdlet.ParameterSetName -eq 'DN') {
        $entry = Invoke-AdsecLdapSearch -BaseDN $DistinguishedName -Scope Base -Filter '(objectClass=*)' -Attributes 'nTSecurityDescriptor' -SecurityDescriptor
        if ($null -eq $entry -or $null -eq $entry.nTSecurityDescriptor) { return $null }
        $Bytes = [byte[]]$entry.nTSecurityDescriptor
    }

    $sd = [System.Security.AccessControl.RawSecurityDescriptor]::new($Bytes, 0)
    $aces = foreach ($ace in @($sd.DiscretionaryAcl)) {
        if ($ace -isnot [System.Security.AccessControl.QualifiedAce]) { continue }
        $objectType = [guid]::Empty
        $inheritedObjectType = [guid]::Empty
        if ($ace -is [System.Security.AccessControl.ObjectAce]) {
            if ($ace.ObjectAceFlags -band [System.Security.AccessControl.ObjectAceFlags]::ObjectAceTypePresent) {
                $objectType = $ace.ObjectAceType
            }
            if ($ace.ObjectAceFlags -band [System.Security.AccessControl.ObjectAceFlags]::InheritedObjectAceTypePresent) {
                $inheritedObjectType = $ace.InheritedObjectAceType
            }
        }
        [pscustomobject]@{
            Sid                 = $ace.SecurityIdentifier
            AceQualifier        = [string]$ace.AceQualifier
            AccessMask          = [int]$ace.AccessMask
            ObjectType          = $objectType
            InheritedObjectType = $inheritedObjectType
            IsInherited         = [bool]$ace.IsInherited
            InheritOnly         = [bool]($ace.PropagationFlags -band [System.Security.AccessControl.PropagationFlags]::InheritOnly)
            InheritanceFlags    = [string]$ace.InheritanceFlags
        }
    }

    [pscustomobject]@{
        Owner      = $sd.Owner
        Group      = $sd.Group
        DaclPresent = [bool]($sd.ControlFlags -band [System.Security.AccessControl.ControlFlags]::DiscretionaryAclPresent)
        Protected  = [bool]($sd.ControlFlags -band [System.Security.AccessControl.ControlFlags]::DiscretionaryAclProtected)
        Aces       = @($aces)
    }
}

function Get-AdsecAccessMaskBit {
    <#
    .SYNOPSIS
    Returns the access mask bits of the directory-service rights, from MS-ADTS 5.1.3.2 and MS-DTYP 2.4.3.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    @{
        CreateChild   = 0x1
        DeleteChild   = 0x2
        ListChildren  = 0x4
        Self          = 0x8
        ReadProperty  = 0x10
        WriteProperty = 0x20
        DeleteTree    = 0x40
        ListObject    = 0x80
        ControlAccess = 0x100
        Delete        = 0x10000
        ReadControl   = 0x20000
        WriteDacl     = 0x40000
        WriteOwner    = 0x80000
        GenericAll    = 0x10000000
        GenericWrite  = 0x40000000
        # The expanded form AD stores for full control.
        FullControl   = 0x000F01FF
    }
}

function Test-AdsecAceAppliesToObject {
    <#
    .SYNOPSIS
    Returns $true when an allow ACE takes effect on the object it sits on.

    .DESCRIPTION
    An inherit-only ACE is only passed down, so it does not apply to its own object. An ACE whose
    InheritedObjectType names a class applies to its own object unless it is inherit-only; the class
    only limits which children inherit it.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Ace
    )

    return ($Ace.AceQualifier -eq 'AccessAllowed' -and -not $Ace.InheritOnly)
}

function Test-AdsecAceGrantsRight {
    <#
    .SYNOPSIS
    Returns $true when an allow ACE that takes effect on its object grants a right there.

    .DESCRIPTION
    Rights: ControlAccess (an extended right), WriteProperty, Self (a validated write), CreateChild,
    Delete, GenericAll, WriteDacl and WriteOwner. Full control (GenericAll, or the expanded 0xF01FF)
    grants every right. An ACE with no object type covers every extended right, property, validated
    write or child class; with -ObjectType, an ACE scoped to a different GUID does not count.

    Deny ACEs are not subtracted here. In practice they are rare on the objects these checks read; a
    check that needs them must evaluate the DACL in order.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Ace,

        [Parameter(Mandatory)]
        [ValidateSet('ControlAccess', 'WriteProperty', 'Self', 'CreateChild', 'Delete', 'GenericAll', 'WriteDacl', 'WriteOwner')]
        [string] $Right,

        # The extended right, property, validated write or class GUID the right must cover. Empty for any.
        [guid] $ObjectType = [guid]::Empty
    )

    if (-not (Test-AdsecAceAppliesToObject -Ace $Ace)) { return $false }

    $bits = Get-AdsecAccessMaskBit
    $mask = $Ace.AccessMask
    if (($mask -band $bits.GenericAll) -or (($mask -band $bits.FullControl) -eq $bits.FullControl)) { return $true }
    if ($Right -eq 'GenericAll') { return $false }

    # GENERIC_WRITE maps to WriteProperty, Self and ReadControl on directory objects.
    if ($mask -band $bits.GenericWrite) { $mask = $mask -bor $bits.WriteProperty -bor $bits.Self }

    if (-not ($mask -band $bits[$Right])) { return $false }
    if ($Right -in 'WriteDacl', 'WriteOwner', 'Delete') { return $true }
    return ($Ace.ObjectType -eq [guid]::Empty -or $ObjectType -eq [guid]::Empty -or $Ace.ObjectType -eq $ObjectType)
}

function Get-AdsecAceRight {
    <#
    .SYNOPSIS
    Names the rights an allow ACE grants on its object, for display: for example "WriteProperty (member)",
    "ControlAccess (User-Force-Change-Password)", "GenericAll".

    .DESCRIPTION
    Object types are named from the schema and extended-rights map when one is given
    (Get-AdsecSchemaGuidMap), else shown as GUIDs. Read-only rights are left out: only rights that let a
    principal change the object or read its secrets are named.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Ace,

        [hashtable] $GuidMap
    )

    if ($Ace.AceQualifier -ne 'AccessAllowed') { return }
    $bits = Get-AdsecAccessMaskBit
    $mask = $Ace.AccessMask
    if (($mask -band $bits.GenericAll) -or (($mask -band $bits.FullControl) -eq $bits.FullControl)) { return 'GenericAll' }
    if ($mask -band $bits.GenericWrite) { $mask = $mask -bor $bits.WriteProperty -bor $bits.Self }

    $target = if ($Ace.ObjectType -eq [guid]::Empty) {
        'all'
    } elseif ($GuidMap -and $GuidMap.ContainsKey($Ace.ObjectType.ToString())) {
        $GuidMap[$Ace.ObjectType.ToString()].Name
    } else {
        $Ace.ObjectType.ToString()
    }

    if ($mask -band $bits.WriteDacl) { 'WriteDacl' }
    if ($mask -band $bits.WriteOwner) { 'WriteOwner' }
    if ($mask -band $bits.Delete) { 'Delete' }
    if ($mask -band $bits.DeleteTree) { 'DeleteTree' }
    if ($mask -band $bits.WriteProperty) { "WriteProperty ($target)" }
    if ($mask -band $bits.Self) { "Self ($target)" }
    if ($mask -band $bits.ControlAccess) { "ControlAccess ($target)" }
    if ($mask -band $bits.CreateChild) { "CreateChild ($target)" }
    if ($mask -band $bits.DeleteChild) { "DeleteChild ($target)" }
}
