function Get-AdsecPkiState {
    <#
    .SYNOPSIS
    Reads Active Directory Certificate Services from the configuration partition: the enterprise CAs, the
    certificate templates and the issuance policies linked to groups. Cached for the session.

    .DESCRIPTION
    Returns an object with:
    - Readable: $false when the Public Key Services container could not be read;
    - Cas: enterprise CAs (Name, DistinguishedName, DnsHostName, Templates, Certificates, Descriptor, ComputerSid);
    - Templates: certificate templates (see ConvertTo-AdsecPkiTemplate), with the CAs that publish them;
    - GroupLinkedPolicies: issuance policies with msDS-OIDToGroupLink (Name, Oid, Group);
    - NtAuthCertificates: the certificates in the NTAuth store, as byte arrays;
    - Base: the DN of the Public Key Services container.
    #>
    [CmdletBinding()]
    param()

    $cache = Get-AdsecSessionCache
    if ($cache.ContainsKey('PkiState')) { return $cache['PkiState'] }

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return $null }
    $base = "CN=Public Key Services,CN=Services,$($context.ConfigurationNamingContext)"

    $state = [pscustomobject]@{
        Readable            = $true
        Base                = $base
        Cas                 = @()
        Templates           = @()
        GroupLinkedPolicies = @()
        NtAuthCertificates  = @()
    }
    try {
        $caEntries = @(Invoke-AdsecLdapSearch -BaseDN "CN=Enrollment Services,$base" -Scope OneLevel -Filter '(objectClass=pKIEnrollmentService)' `
                -Attributes 'cn', 'dNSHostName', 'certificateTemplates', 'cACertificate', 'nTSecurityDescriptor' -SecurityDescriptor)
        $templateEntries = @(Invoke-AdsecLdapSearch -BaseDN "CN=Certificate Templates,$base" -Scope OneLevel -Filter '(objectClass=pKICertificateTemplate)' `
                -Attributes 'cn', 'displayName', 'msPKI-Template-Schema-Version', 'msPKI-Certificate-Name-Flag', 'msPKI-Enrollment-Flag', 'msPKI-RA-Signature',
                'pKIExtendedKeyUsage', 'msPKI-Certificate-Application-Policy', 'msPKI-Certificate-Policy', 'msPKI-RA-Application-Policies',
                'msPKI-Minimal-Key-Size', 'nTSecurityDescriptor' -SecurityDescriptor)
        $oidEntries = @(Invoke-AdsecLdapSearch -BaseDN "CN=OID,$base" -Scope OneLevel -Filter '(msDS-OIDToGroupLink=*)' -Attributes 'displayName', 'msPKI-Cert-Template-OID', 'msDS-OIDToGroupLink')
        $ntAuth = Get-AdsecObjectByDn -DistinguishedName "CN=NTAuthCertificates,$base" -Attributes 'cACertificate'
    } catch {
        Write-Verbose "Could not read AD CS objects: $_"
        $state.Readable = $false
        $cache['PkiState'] = $state
        return $state
    }

    $published = @{}
    $state.Cas = @(foreach ($entry in $caEntries) {
            $templates = @($entry.certificateTemplates | Where-Object { $_ })
            foreach ($name in $templates) {
                if (-not $published.ContainsKey($name)) { $published[$name] = [System.Collections.Generic.List[string]]::new() }
                $published[$name].Add([string]$entry.cn)
            }
            $computerSid = $null
            if ($entry.dNSHostName) {
                $computer = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter "(&(objectCategory=computer)(dNSHostName=$($entry.dNSHostName)))" -Attributes 'objectSid' | Select-Object -First 1
                if ($computer -and $computer.objectSid) { $computerSid = ConvertTo-AdsecSid -Value $computer.objectSid }
            }
            [pscustomobject]@{
                Name              = [string]$entry.cn
                DistinguishedName = $entry.DistinguishedName
                DnsHostName       = [string]$entry.dNSHostName
                Templates         = $templates
                Certificates      = @(ConvertTo-AdsecByteArrayList -Value $entry.cACertificate)
                Descriptor        = if ($entry.nTSecurityDescriptor) { Get-AdsecSecurityDescriptor -Bytes ([byte[]]$entry.nTSecurityDescriptor) }
                ComputerSid       = $computerSid
            }
        })

    $state.Templates = @(foreach ($entry in $templateEntries) {
            $publishedBy = if ($published.ContainsKey([string]$entry.cn)) { @($published[[string]$entry.cn]) } else { @() }
            ConvertTo-AdsecPkiTemplate -Entry $entry -PublishedBy $publishedBy
        })

    $state.GroupLinkedPolicies = @(foreach ($entry in $oidEntries) {
            [pscustomobject]@{ Name = [string]$entry.displayName; Oid = [string]$entry.'msPKI-Cert-Template-OID'; Group = [string]$entry.'msDS-OIDToGroupLink' }
        })
    if ($ntAuth) { $state.NtAuthCertificates = @(ConvertTo-AdsecByteArrayList -Value $ntAuth.cACertificate) }

    $cache['PkiState'] = $state
    return $state
}

function ConvertTo-AdsecByteArrayList {
    <#
    .SYNOPSIS
    Returns the values of a binary attribute as a list of byte arrays, whether it held one value or several.
    #>
    [CmdletBinding()]
    param([AllowNull()] [object] $Value)

    if ($null -eq $Value) { return }
    if ($Value -is [byte[]]) { return , $Value }
    foreach ($item in $Value) { if ($item -is [byte[]]) { , $item } }
}

function ConvertTo-AdsecPkiTemplate {
    <#
    .SYNOPSIS
    Turns a certificate template entry into an object with the properties the AD CS checks use.

    .DESCRIPTION
    The effective EKUs are msPKI-Certificate-Application-Policy for schema version 2 and later templates
    that set it, else pKIExtendedKeyUsage. A template with no EKU allows any purpose.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Entry,

        [string[]] $PublishedBy = @()
    )

    $schemaVersion = if ($Entry.'msPKI-Template-Schema-Version') { [int]$Entry.'msPKI-Template-Schema-Version' } else { 1 }
    $nameFlag = ConvertTo-AdsecUInt32 -Value $Entry.'msPKI-Certificate-Name-Flag'
    $enrollmentFlag = ConvertTo-AdsecUInt32 -Value $Entry.'msPKI-Enrollment-Flag'
    $raSignature = if ($Entry.'msPKI-RA-Signature') { [int]$Entry.'msPKI-RA-Signature' } else { 0 }
    $applicationPolicy = @($Entry.'msPKI-Certificate-Application-Policy' | Where-Object { $_ })
    $ekus = if ($schemaVersion -ge 2 -and $applicationPolicy.Count -gt 0) { $applicationPolicy } else { @($Entry.pKIExtendedKeyUsage | Where-Object { $_ }) }
    $raPolicies = (@($Entry.'msPKI-RA-Application-Policies' | Where-Object { $_ }) -join ' ')
    $oid = Get-AdsecPkiOid
    $noEku = $ekus.Count -eq 0
    $anyPurpose = $noEku -or ($ekus -contains $oid.AnyPurpose)
    $authentication = $anyPurpose -or @($ekus | Where-Object { $_ -in $oid.ClientAuthentication, $oid.PkinitClient, $oid.SmartCardLogon }).Count -gt 0
    $managerApproval = [bool]($enrollmentFlag -band 0x2)

    [pscustomobject]@{
        Name                   = [string]$Entry.cn
        DisplayName            = if ($Entry.displayName) { [string]$Entry.displayName } else { [string]$Entry.cn }
        DistinguishedName      = $Entry.DistinguishedName
        SchemaVersion          = $schemaVersion
        NameFlag               = $nameFlag
        EnrollmentFlag         = $enrollmentFlag
        RaSignature            = $raSignature
        Ekus                   = @($ekus)
        NoEku                  = $noEku
        AnyPurpose             = $anyPurpose
        Authentication         = $authentication
        RequestAgent           = $ekus -contains $oid.CertificateRequestAgent
        Policies               = @($Entry.'msPKI-Certificate-Policy' | Where-Object { $_ })
        MinimalKeySize         = if ($Entry.'msPKI-Minimal-Key-Size') { [int]$Entry.'msPKI-Minimal-Key-Size' } else { 0 }
        IsEcc                  = $raPolicies -match 'msPKI-Asymmetric-Algorithm`PZPWSTR`(ECDH|ECDSA)'
        # CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT (0x1) and CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT_ALT_NAME (0x10000).
        SuppliesSubject        = [bool]($nameFlag -band 0x00010001)
        ManagerApproval        = $managerApproval
        Unguarded              = (-not $managerApproval) -and $raSignature -eq 0
        # CT_FLAG_NO_SECURITY_EXTENSION.
        NoSecurityExtension    = [bool]($enrollmentFlag -band 0x80000)
        # Schema version 1 templates accept requests signed by any enrollment agent; later ones only when
        # they require an agent signature with the Certificate Request Agent policy.
        AcceptsEnrollmentAgent = (-not $managerApproval) -and ($schemaVersion -le 1 -or ($raSignature -ge 1 -and $raPolicies -match [regex]::Escape($oid.CertificateRequestAgent)))
        PublishedBy            = @($PublishedBy)
        Published              = $PublishedBy.Count -gt 0
        Descriptor             = if ($Entry.nTSecurityDescriptor) { Get-AdsecSecurityDescriptor -Bytes ([byte[]]$Entry.nTSecurityDescriptor) }
    }
}

function Get-AdsecPkiOid {
    <#
    .SYNOPSIS
    Returns the object identifiers of the EKUs the AD CS checks look for.
    #>
    [CmdletBinding()]
    param()

    [pscustomobject]@{
        ClientAuthentication    = '1.3.6.1.5.5.7.3.2'
        PkinitClient            = '1.3.6.1.5.2.3.4'
        SmartCardLogon          = '1.3.6.1.4.1.311.20.2.2'
        AnyPurpose              = '2.5.29.37.0'
        CertificateRequestAgent = '1.3.6.1.4.1.311.20.2.1'
    }
}

function ConvertTo-AdsecUInt32 {
    <#
    .SYNOPSIS
    Reads a flags attribute stored as a signed 32-bit integer as an unsigned value. 0 when empty.
    #>
    [CmdletBinding()]
    [OutputType([long])]
    param([AllowNull()] [object] $Value)

    if ($null -eq $Value -or "$Value" -eq '') { return [long]0 }
    return ([long]$Value) -band 0xFFFFFFFFL
}

function Get-AdsecTemplateEnrollee {
    <#
    .SYNOPSIS
    Returns the principals outside Tier 0 that can enroll for (or auto-enroll in) a certificate template:
    through the enrollment extended rights, all extended rights, or full control. One object per principal.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Template,

        [Parameter(Mandatory)]
        [pscustomobject] $Privileged
    )

    if ($null -eq $Template.Descriptor) { return }
    $rights = @{ Property = @(); ExtendedRight = @('Certificate-Enrollment', 'Certificate-AutoEnrollment') }
    foreach ($grant in Get-AdsecControlPrincipal -Descriptor $Template.Descriptor -Privileged $Privileged -RightParameters $rights) {
        $enroll = @($grant.Rights | Where-Object { $_ -eq 'GenericAll' -or $_ -like 'ControlAccess*' })
        if ($enroll.Count -eq 0) { continue }
        [pscustomobject]@{ Sid = $grant.Sid; Rights = $enroll }
    }
}

function New-AdsecTemplateRow {
    <#
    .SYNOPSIS
    Returns a result row for a certificate template: Template, the columns given, Published by and Enrollees.
    Excluding the template's name, display name or DN hides the row.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Template,

        [object[]] $Enrollee = @(),

        [System.Collections.Specialized.OrderedDictionary] $Column = [ordered]@{},

        [switch] $NoEnrollee
    )

    $row = [ordered]@{ _Ids = @($Template.Name, $Template.DisplayName, $Template.DistinguishedName); Template = $Template.DisplayName }
    foreach ($key in $Column.Keys) { $row[$key] = $Column[$key] }
    $row['Published by'] = Format-AdsecList -Value $Template.PublishedBy -Max 3
    if (-not $NoEnrollee) { $row['Enrollees outside Tier 0'] = Format-AdsecList -Value @($Enrollee | ForEach-Object { Get-AdsecPrincipalLabel -Sid $_.Sid }) -Max 4 }
    [pscustomobject]$row
}

function Get-AdsecPkiExpectedSid {
    <#
    .SYNOPSIS
    Returns the SIDs that legitimately hold rights on AD CS objects without being Tier 0: the CA computer
    accounts and Cert Publishers.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)] [pscustomobject] $State)

    $context = Get-AdsecLdapContext
    @(
        foreach ($ca in $State.Cas) { if ($ca.ComputerSid) { $ca.ComputerSid.ToString() } }
        if ($context -and $context.DomainSid) { "$($context.DomainSid.Value)-517" }
    )
}

function Get-AdsecCertificateWeakness {
    <#
    .SYNOPSIS
    Returns the weaknesses of a certificate: an RSA key under 2048 bits, a small RSA public exponent, an RSA
    key with the ROCA fingerprint (CVE-2017-15361), a DSA key, an elliptic-curve key under 256 bits, or an
    MD2, MD4, MD5, SHA-0 or SHA-1 signature. Returns nothing when the certificate is strong, and "Unreadable"
    when it cannot be parsed.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)] [byte[]] $Bytes)

    try {
        $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($Bytes)
    } catch {
        return 'Unreadable'
    }
    $keyOid = [string]$certificate.PublicKey.Oid.Value
    if ($keyOid -eq '1.2.840.10040.4.1') { 'DSA key' }
    elseif ($keyOid -eq '1.2.840.113549.1.1.1') {
        $rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPublicKey($certificate)
        if ($rsa) {
            if ($rsa.KeySize -lt 2048) { "RSA $($rsa.KeySize)-bit key" }
            $parameters = $rsa.ExportParameters($false)
            $exponent = [System.Numerics.BigInteger]::new([byte[]](@($parameters.Exponent[($parameters.Exponent.Length - 1)..0]) + [byte]0))
            if ($exponent -lt 65537) { "RSA public exponent $exponent" }
            if (Test-AdsecRocaModulus -Modulus $parameters.Modulus) { 'RSA key with the ROCA fingerprint (CVE-2017-15361)' }
        }
    } else {
        $ecdsa = [System.Security.Cryptography.X509Certificates.ECDsaCertificateExtensions]::GetECDsaPublicKey($certificate)
        if ($ecdsa -and $ecdsa.KeySize -lt 256) { "EC $($ecdsa.KeySize)-bit key" }
    }
    # md2, md4, md5 and sha1 with RSA; SHA-0 with RSA and DSA (OIWSEC); sha1 with DSA and ECDSA.
    $weakSignatures = @{
        '1.2.840.113549.1.1.2' = 'MD2'; '1.2.840.113549.1.1.3' = 'MD4'; '1.2.840.113549.1.1.4' = 'MD5'; '1.2.840.113549.1.1.5' = 'SHA-1'
        '1.3.14.3.2.15' = 'SHA-0'; '1.3.14.3.2.12' = 'SHA-0'; '1.3.14.3.2.13' = 'SHA-0'; '1.3.14.3.2.29' = 'SHA-1'
        '1.2.840.10040.4.3' = 'SHA-1'; '1.2.840.10045.4.1' = 'SHA-1'
    }
    $signatureOid = [string]$certificate.SignatureAlgorithm.Value
    if ($weakSignatures.ContainsKey($signatureOid)) { "$($weakSignatures[$signatureOid]) signature" }
    elseif ([string]$certificate.SignatureAlgorithm.FriendlyName -match 'md2|md4|md5|sha1') { "$($certificate.SignatureAlgorithm.FriendlyName) signature" }
}

function Test-AdsecRocaModulus {
    <#
    .SYNOPSIS
    Returns $true when an RSA modulus has the fingerprint of keys made by the vulnerable Infineon library
    (ROCA, CVE-2017-15361): for every small prime p tested, the modulus mod p is a power of 65537 mod p.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [byte[]] $Modulus)

    # Big-endian bytes to an unsigned BigInteger.
    $value = [System.Numerics.BigInteger]::new([byte[]](@($Modulus[($Modulus.Length - 1)..0]) + [byte]0))
    if ($value -le 0) { return $false }
    $primes = 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97, 101, 103, 107, 109, 113, 127, 131, 137, 139, 149, 151, 157, 163, 167
    foreach ($p in $primes) {
        $powers = [System.Collections.Generic.HashSet[int]]::new()
        $x = 1
        do { [void]$powers.Add($x); $x = ($x * (65537 % $p)) % $p } while ($x -ne 1)
        if (-not $powers.Contains([int][System.Numerics.BigInteger]::Remainder($value, $p))) { return $false }
    }
    return $true
}

function ConvertFrom-AdsecCertificateBlob {
    <#
    .SYNOPSIS
    Returns the DER certificate inside a serialized certificate store entry (the Blob value Group Policy
    writes under SystemCertificates), or $null. The blob is a list of properties (ID, reserved, length,
    data); property 32 (CERT_CERT_PROP_ID) holds the certificate.
    #>
    [CmdletBinding()]
    param([AllowNull()] [byte[]] $Blob)

    if ($null -eq $Blob) { return $null }
    $i = 0
    while ($i + 12 -le $Blob.Length) {
        $id = [System.BitConverter]::ToUInt32($Blob, $i)
        $length = [System.BitConverter]::ToUInt32($Blob, $i + 8)
        $i += 12
        if ($length -gt $Blob.Length - $i) { return $null }
        if ($id -eq 32) { return , [byte[]]$Blob[$i..($i + $length - 1)] }
        $i += $length
    }
    return $null
}

function Format-AdsecEku {
    <#
    .SYNOPSIS
    Returns a template's EKUs as readable names for a table cell.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [pscustomobject] $Template)

    if ($Template.NoEku) { return 'None (any purpose)' }
    $names = @{
        '1.3.6.1.5.5.7.3.2'      = 'Client Authentication'
        '1.3.6.1.5.5.7.3.1'      = 'Server Authentication'
        '1.3.6.1.5.2.3.4'        = 'PKINIT Client Authentication'
        '1.3.6.1.4.1.311.20.2.2' = 'Smart Card Logon'
        '2.5.29.37.0'            = 'Any Purpose'
        '1.3.6.1.4.1.311.20.2.1' = 'Certificate Request Agent'
        '1.3.6.1.5.5.7.3.4'      = 'Secure Email'
        '1.3.6.1.4.1.311.10.3.4' = 'Encrypting File System'
        '1.3.6.1.5.5.7.3.3'      = 'Code Signing'
    }
    Format-AdsecList -Value @($Template.Ekus | ForEach-Object { if ($names.ContainsKey($_)) { $names[$_] } else { $_ } }) -Max 4
}
