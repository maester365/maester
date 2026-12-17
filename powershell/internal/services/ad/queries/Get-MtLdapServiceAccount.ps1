function Get-MtLdapServiceAccount {
    <#
    .SYNOPSIS
    Collects standalone, group and delegated managed service accounts, their delegation settings and, for gMSAs,
    managed-password retrieval authorization without requesting the password.
    .NOTES
    Author: Mario Contestabile
    LinkedIn: https://www.linkedin.com/in/mario-contestabile/
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [System.DirectoryServices.Protocols.LdapConnection] $Connection,
        [string] $SearchBase
    )

    if ([string]::IsNullOrWhiteSpace($SearchBase)) {
        $SearchBase = (Get-MtLdapRootDse -Connection $Connection).DefaultNamingContext
    }

    function ConvertTo-MtGmsaSidFilterValue {
        param([Parameter(Mandatory)][object]$Sid)

        # Convert the textual SID to the escaped little-endian binary form required by an LDAP objectSid equality filter.
        $sidValue = if ($null -ne $Sid.PSObject.Properties['Value']) { [string]$Sid.Value } else { [string]$Sid }
        $parts = $sidValue -split '-'
        if ($parts.Count -lt 4 -or $parts[0] -ne 'S') { return $null }

        $bytes = [System.Collections.Generic.List[byte]]::new()
        $bytes.Add([byte]$parts[1])
        $bytes.Add([byte]($parts.Count - 3))
        $authority = [uint64]$parts[2]
        for ($shift = 40; $shift -ge 0; $shift -= 8) {
            $bytes.Add([byte](($authority -shr $shift) -band 0xff))
        }
        for ($index = 3; $index -lt $parts.Count; $index++) {
            $bytes.AddRange([BitConverter]::GetBytes([uint32]$parts[$index]))
        }
        return (($bytes | ForEach-Object { '\{0:x2}' -f $_ }) -join '')
    }

    # Request the authorization descriptor only. The managed-password value is intentionally excluded.
    $attributes = @(
        'distinguishedName','name','sAMAccountName','dNSHostName','whenCreated','whenChanged',
        'objectSid','objectClass','userAccountControl','msDS-GroupMSAMembership','msDS-DelegatedMSAState',
        'msDS-AllowedToDelegateTo','msDS-AllowedToActOnBehalfOfOtherIdentity'
    )
    $entries = @(Invoke-MtLdapSearch -Connection $Connection -SearchBase $SearchBase -Scope Subtree -Filter '(|(objectClass=msDS-ManagedServiceAccount)(objectClass=msDS-GroupManagedServiceAccount)(objectClass=msDS-DelegatedManagedServiceAccount))' -Attributes $attributes)

    $broadSidMap = [ordered]@{
        'S-1-1-0'='Everyone'
        'S-1-5-7'='Anonymous Logon'
        'S-1-5-11'='Authenticated Users'
        'S-1-5-32-545'='BUILTIN\Users'
    }

    function Get-MtGmsaBroadPrincipalName {
        param([string]$Sid)
        if ($broadSidMap.Contains($Sid)) { return $broadSidMap[$Sid] }
        if ($Sid -match '^S-1-5-21-\d+-\d+-\d+-513$') { return 'Domain Users' }
        if ($Sid -match '^S-1-5-21-\d+-\d+-\d+-515$') { return 'Domain Computers' }
        return $null
    }

    function Test-MtGmsaPasswordRetrievalAccessMask {
        param([object]$AccessMask)
        try {
            $signedMask=[int64]$AccessMask
            if($signedMask -lt 0){$signedMask+=4294967296L}
            if($signedMask -gt [uint32]::MaxValue){return $false}
            $mask=[uint32]$signedMask
        } catch { return $false }
        $rightDsReadProperty=[uint32]0x00000010
        $genericAll=[uint32]0x10000000
        $genericRead=[uint32]2147483648
        return (($mask -band $rightDsReadProperty) -ne 0) -or (($mask -band $genericAll) -ne 0) -or (($mask -band $genericRead) -ne 0)
    }

    # Cache SID lookups for this collection because the same host or group often authorizes several gMSAs.
    $sidResolutionCache = @{}

    return @($entries | ForEach-Object {
        $entry = $_
        $objectClasses = @($entry.objectClass | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
        $serviceAccountType = if ($objectClasses -contains 'msDS-DelegatedManagedServiceAccount') { 'DelegatedManagedServiceAccount' }
            elseif ($objectClasses -contains 'msDS-GroupManagedServiceAccount') { 'GroupManagedServiceAccount' }
            elseif ($objectClasses -contains 'msDS-ManagedServiceAccount') { 'ManagedServiceAccount' }
            else { 'Unknown' }
        $descriptorError = $null
        $descriptorStatus = 'Unknown'
        $descriptor = $null
        $rawDescriptor = $entry.'msDS-GroupMSAMembership'

        # Password-retrieval authorization is only evaluated for gMSAs (AD-MSA-02 and AD-MSA-03).
        if ($serviceAccountType -ne 'GroupManagedServiceAccount') {
            $descriptorStatus = 'NotApplicable'
        } elseif ($null -eq $rawDescriptor) {
            $descriptorStatus = 'AuthorizationDescriptorAbsent'
        } else {
            if ($null -ne $rawDescriptor.PSObject.Properties['Value']) {
                $rawDescriptor = $rawDescriptor.Value
            }
            while ($rawDescriptor -is [System.Array] -and $rawDescriptor -isnot [byte[]]) {
                $items=@($rawDescriptor)
                $allBytes=$items.Count -gt 0 -and @($items|Where-Object{$_ -isnot [byte] -and -not($_ -is [int] -and $_ -ge 0 -and $_ -le 255)}).Count -eq 0
                if($allBytes){$rawDescriptor=[byte[]]@($items|ForEach-Object{[byte]$_});break}
                if($items.Count -eq 0){$descriptorStatus='AuthorizationDescriptorEmpty';break}
                if($items.Count -ne 1){$descriptorStatus='AuthorizationDescriptorUnsupportedShape';$descriptorError="Authorization descriptor returned $($items.Count) values.";break}
                $rawDescriptor=$items[0]
                if ($null -ne $rawDescriptor -and $null -ne $rawDescriptor.PSObject.Properties['Value']) {$rawDescriptor=$rawDescriptor.Value}
            }

            if($rawDescriptor -is [byte[]]){
                if($rawDescriptor.Length -eq 0){
                    $descriptorStatus='AuthorizationDescriptorEmpty'
                } else {
                    try{
                        $descriptor=ConvertFrom-MtLdapSecurityDescriptor -RawSecurityDescriptor $rawDescriptor
                        if($null -ne $descriptor){$descriptorStatus='Complete'}else{$descriptorStatus='AuthorizationDescriptorParseFailure';$descriptorError='Security descriptor parser returned no result.'}
                    }catch{$descriptorStatus='AuthorizationDescriptorParseFailure';$descriptorError=$_.Exception.Message}
                }
            } elseif($descriptorStatus -eq 'Unknown') {
                $descriptorStatus='AuthorizationDescriptorUnsupportedShape'
                $descriptorError="Unsupported authorization descriptor type: $($rawDescriptor.GetType().FullName)"
            }
        }

        $trustees=@()
        if($null -ne $descriptor){
            $trustees=@($descriptor.Access | Where-Object { $_.AccessControlType -eq 'Allow' -and (Test-MtGmsaPasswordRetrievalAccessMask -AccessMask $_.AccessMask) } | ForEach-Object {
                $ace = $_
                $sid=[string]$ace.Sid
                $resolution = $null


                $broadPrincipalName=Get-MtGmsaBroadPrincipalName -Sid $sid
                if($broadPrincipalName){
                    $resolution=[pscustomobject][ordered]@{
                        Status='WellKnownBroadPrincipal';Name=$broadPrincipalName;SamAccountName=$null
                        DistinguishedName=$null;ObjectClass=$null;Error=$null
                    }
                } elseif($sidResolutionCache.ContainsKey($sid)) {
                    $resolution=$sidResolutionCache[$sid]
                } else {
                    try {
                        $sidFilter=ConvertTo-MtGmsaSidFilterValue -Sid $sid
                        if($null -eq $sidFilter){
                            $resolution=[pscustomobject][ordered]@{Status='ResolutionError';Name=$null;SamAccountName=$null;DistinguishedName=$null;ObjectClass=$null;Error='SID could not be converted to an LDAP filter value.'}
                        } else {
                            # Resolve the authorized SID through LDAP without reading the managed-password attribute.
                            $principal=Invoke-MtLdapSearch -Connection $Connection -SearchBase $SearchBase -Scope Subtree -Filter "(objectSid=$sidFilter)" -Attributes @('distinguishedName','name','sAMAccountName','objectClass','objectSid') -PageSize 0 | Select-Object -First 1
                            if($null -eq $principal){
                                $resolution=[pscustomobject][ordered]@{Status='Unresolved';Name=$null;SamAccountName=$null;DistinguishedName=$null;ObjectClass=$null;Error=$null}
                            } else {
                                $classes=@($principal.objectClass)
                                $leafClass=if($classes.Count){[string]$classes[-1]}else{$null}
                                $status=switch -Regex ($leafClass) {
                                    '^group$' {'ResolvedGroup';break}
                                    '^computer$' {'ResolvedComputer';break}
                                    '^user$' {'ResolvedUser';break}
                                    '^foreignSecurityPrincipal$' {'ForeignSecurityPrincipal';break}
                                    default {'ResolvedPrincipal'}
                                }
                                $resolution=[pscustomobject][ordered]@{
                                    Status=$status;Name=[string]$principal.name;SamAccountName=[string]$principal.sAMAccountName
                                    DistinguishedName=[string]$principal.DistinguishedName;ObjectClass=$leafClass;Error=$null
                                }
                            }
                        }
                    } catch {
                        $resolution=[pscustomobject][ordered]@{Status='ResolutionError';Name=$null;SamAccountName=$null;DistinguishedName=$null;ObjectClass=$null;Error=$_.Exception.Message}
                    }
                    $sidResolutionCache[$sid]=$resolution
                }

                $isUnresolved=$resolution.Status -in @('Unresolved','ResolutionError','ForeignSecurityPrincipal')
                [pscustomobject][ordered]@{
                    Sid=$sid
                    Name=if($resolution.Name){$resolution.Name}else{[string]$ace.IdentityReference}
                    SamAccountName=$resolution.SamAccountName
                    DistinguishedName=$resolution.DistinguishedName
                    ObjectClass=$resolution.ObjectClass
                    ResolutionStatus=$resolution.Status
                    ResolutionError=$resolution.Error
                    Classification=if($broadPrincipalName){'Broad'}elseif($isUnresolved){'Unresolved'}else{'Delegated'}
                    BroadPrincipalName=$broadPrincipalName
                    AccessMask=$ace.AccessMask
                    IsInherited=[bool]$ace.IsInherited
                    AuthorizationSource='msDS-GroupMSAMembership'
                    AuthorizationType=if($resolution.Status -eq 'ResolvedGroup'){'DirectGroup'}else{'DirectPrincipal'}
                    NestedExpansionStatus=if($resolution.Status -eq 'ResolvedGroup'){'NotEvaluated'}else{'NotApplicable'}
                }
            })
        }

        $rawUserAccountControl=$entry.userAccountControl
        if($null -ne $rawUserAccountControl -and $null -ne $rawUserAccountControl.PSObject.Properties['Value']){$rawUserAccountControl=$rawUserAccountControl.Value}
        if($rawUserAccountControl -is [System.Array]){$rawUserAccountControl=@($rawUserAccountControl)[0]}
        $enabled=$null
        $uac=[pscustomobject]@{TrustedForDelegation=$null;TrustedToAuthForDelegation=$null}
        if($null -ne $rawUserAccountControl){
            try{$uac=ConvertFrom-MtLdapUserAccountControl -UserAccountControl ([int]$rawUserAccountControl)}catch{Write-Verbose "Could not decode userAccountControl for $($entry.DistinguishedName): $_"}
        }
        if($null -ne $rawUserAccountControl){
            try{$enabled=(([uint32]$rawUserAccountControl -band [uint32]0x00000002) -eq 0)}catch{$enabled=$null}
        }

        [pscustomobject][ordered]@{
            DistinguishedName=[string]$entry.DistinguishedName
            Name=[string]$entry.name
            SamAccountName=[string]$entry.sAMAccountName
            DnsHostName=[string]$entry.dNSHostName
            Created=$entry.whenCreated
            Modified=$entry.whenChanged
            Sid=$entry.objectSid
            ObjectClass=$objectClasses
            ServiceAccountType=$serviceAccountType
            DelegatedMsaState=$entry.'msDS-DelegatedMSAState'
            Enabled=$enabled
            TrustedForDelegation=$uac.TrustedForDelegation
            TrustedToAuthForDelegation=$uac.TrustedToAuthForDelegation
            AllowedToDelegateTo=[string[]]@($entry.'msDS-AllowedToDelegateTo' | Where-Object { $null -ne $_ })
            HasResourceBasedConstrainedDelegation=($null -ne $entry.'msDS-AllowedToActOnBehalfOfOtherIdentity')
            PasswordRetrievalTrustees=$trustees
            BroadPasswordRetrievalTrustees=@($trustees|Where-Object Classification -eq 'Broad')
            UnresolvedPasswordRetrievalTrustees=@($trustees|Where-Object Classification -eq 'Unresolved')
            AuthorizationEvidenceComplete=($descriptorStatus -eq 'Complete')
            AuthorizationEvidenceStatus=$descriptorStatus
            AuthorizationCollectionError=$descriptorError
        }
    })
}
