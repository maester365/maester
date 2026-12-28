function Test-MtAdsecBitLockerKeyReaders {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can read BitLocker recovery passwords or TPM owner information stored in the directory.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4019',
        Title        = 'Only intended principals should be able to read BitLocker recovery keys',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Computer',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1552', 'T1006'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $map = Get-AdsecSchemaGuidMap
    $secrets = @('msFVE-RecoveryPassword', 'msFVE-KeyPackage', 'msTPM-OwnerInformation' | Where-Object { $map -and $map.ByName.ContainsKey($_) })
    if ($secrets.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.4019' -Rows @() -PassSummary 'The BitLocker and TPM attributes are not in the schema, so no recovery information can be stored in the directory.' -FailSummary 'Not applicable.')
    }
    # Reading a confidential attribute needs control access on it, full control, or ownership (an owner can grant
    # itself access). The owner of a computer can do the same on the recovery objects below it, through inheritance.
    function Get-SecretReader([byte[]] $Bytes, [string[]] $Attributes, [switch] $IncludeOwner, [string] $SkipOwner) {
        $descriptor = Get-AdsecSecurityDescriptor -Bytes $Bytes
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -RightParameters @{ Property = @(); ExtendedRight = $Attributes } -IncludeOwner:$IncludeOwner) {
            if ($SkipOwner -and $grant.Sid -eq $SkipOwner) { continue }
            $read = @($grant.Rights | Where-Object { $_ -eq 'GenericAll' -or $_ -like 'ControlAccess*' -or $_ -like 'Owner*' })
            if ($read.Count -gt 0) { [pscustomobject]@{ Sid = $grant.Sid; Rights = $read } }
        }
    }
    $readers = @{}
    function Push-SecretReader($Found, [string] $Computer, [string] $Data) {
        foreach ($reader in @($Found)) {
            if ($null -eq $reader) { continue }
            if (-not $readers.ContainsKey($reader.Sid)) {
                $readers[$reader.Sid] = [pscustomobject]@{
                    Computers = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                    Rights    = [System.Collections.Generic.SortedSet[string]]::new()
                    Data      = [System.Collections.Generic.SortedSet[string]]::new()
                }
            }
            [void]$readers[$reader.Sid].Computers.Add($Computer)
            [void]$readers[$reader.Sid].Data.Add($Data)
            foreach ($right in $reader.Rights) { [void]$readers[$reader.Sid].Rights.Add($right) }
        }
    }
    $read = 0
    $unread = 0
    $fve = @($secrets | Where-Object { $_ -like 'msFVE-*' })
    if ($fve.Count -gt 0) {
        $recovery = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(objectClass=msFVE-RecoveryInformation)' -Attributes 'nTSecurityDescriptor' -SecurityDescriptor)
        $parents = @{}
        foreach ($item in $recovery) {
            if ($item.DistinguishedName -match '^(?:[^,\\]|\\.)+,(.+)$') { $parents[$Matches[1]] = $null }
        }
        if ($parents.Count -gt 0) {
            foreach ($computer in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(objectCategory=computer)' -Attributes 'sAMAccountName', 'objectSid', 'nTSecurityDescriptor' -SecurityDescriptor) {
                if ($parents.ContainsKey([string]$computer.DistinguishedName)) { $parents[[string]$computer.DistinguishedName] = $computer }
            }
        }
        foreach ($item in $recovery) {
            $read++
            if ($null -eq $item.nTSecurityDescriptor) { $unread++; continue }
            $parentDn = if ($item.DistinguishedName -match '^(?:[^,\\]|\\.)+,(.+)$') { $Matches[1] }
            $parent = $parents[$parentDn]
            $name = if ($parent) { [string]$parent.sAMAccountName } else { Get-AdsecDnLabel -DistinguishedName $parentDn }
            $self = if ($parent -and $parent.objectSid) { ConvertTo-AdsecSid -Value $parent.objectSid }
            # The recovery object is created by the computer itself, which owns it and may read its own key.
            Push-SecretReader (Get-SecretReader -Bytes ([byte[]]$item.nTSecurityDescriptor) -Attributes $fve -IncludeOwner -SkipOwner $self) $name 'BitLocker recovery'
            if ($parent -and $parent.nTSecurityDescriptor) {
                $owner = (Get-AdsecSecurityDescriptor -Bytes ([byte[]]$parent.nTSecurityDescriptor)).Owner
                if ($owner) {
                    $ownerSid = $owner.ToString()
                    if ($ownerSid -ne $self -and $ownerSid -notin 'S-1-5-18', 'S-1-3-0' -and -not (Test-AdsecPrivilegedSid -Sid $ownerSid -Privileged $privileged -AsTrustee)) {
                        Push-SecretReader ([pscustomobject]@{ Sid = $ownerSid; Rights = @('Owner of the computer (can grant itself access)') }) $name 'BitLocker recovery'
                    }
                }
            }
        }
    }
    if ($secrets -contains 'msTPM-OwnerInformation') {
        $tpm = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(|(&(objectCategory=computer)(msTPM-OwnerInformation=*))(objectClass=msTPM-InformationObject))' -Attributes 'sAMAccountName', 'objectSid', 'objectClass', 'nTSecurityDescriptor' -SecurityDescriptor)
        foreach ($item in $tpm) {
            $read++
            if ($null -eq $item.nTSecurityDescriptor) { $unread++; continue }
            $isComputer = @($item.objectClass) -contains 'computer'
            $name = if ($isComputer) { [string]$item.sAMAccountName } else { 'TPM ' + (Get-AdsecDnLabel -DistinguishedName $item.DistinguishedName) }
            $self = if ($isComputer -and $item.objectSid) { ConvertTo-AdsecSid -Value $item.objectSid }
            Push-SecretReader (Get-SecretReader -Bytes ([byte[]]$item.nTSecurityDescriptor) -Attributes @('msTPM-OwnerInformation') -IncludeOwner -SkipOwner $self) $name 'TPM owner information'
        }
    }
    if ($read -gt 0 -and $unread -eq $read) { return (Complete-AdsecInvestigate -Reason 'The permissions of the BitLocker recovery and TPM objects could not be read.') }
    $rows = foreach ($sid in $readers.Keys) {
        [pscustomobject]@{
            _Ids        = @($sid, (Resolve-AdsecSid -Sid $sid))
            Principal   = Get-AdsecPrincipalLabel -Sid $sid
            Computers   = $readers[$sid].Computers.Count
            Examples    = Format-AdsecList -Value @($readers[$sid].Computers) -Max 3
            Information = @($readers[$sid].Data) -join ', '
            Rights      = @($readers[$sid].Rights) -join ', '
        }
    }
    $note = if ($unread -gt 0) { "The permissions of $unread recovery or TPM object(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4019' -Rows $rows -Note $note `
        -PassSummary $(if ($read) { "Well done. Only Tier 0 principals can read the $read BitLocker recovery and TPM object(s) stored in the directory." } else { 'No BitLocker recovery or TPM owner information is stored in the directory.' }) `
        -FailSummary '{0} principal(s) outside Tier 0 can read BitLocker recovery passwords or TPM owner information. Confirm each is intended.')
}
