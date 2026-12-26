function Get-MtAdPublishedCertificateTemplate {
    [CmdletBinding()]
    param()

    # Match the AD-CS-01 projection. Missing and malformed numbers are unknown.
    # Each consumer decides which observations are necessary for its own verdict.
    $readNumber = {
        param($Value, [switch] $SignatureCount)
        if ($null -eq $Value -or $Value -is [bool] -or ($Value -is [array] -and $Value -isnot [byte[]])) { return $null }
        $decoded = ConvertFrom-MtLdapValue -Value $Value
        $number = 0L
        if (-not [long]::TryParse([string]$decoded, [ref]$number)) { return $null }
        if ($SignatureCount -and ($number -lt 0 -or $number -gt [int]::MaxValue)) { return $null }
        if ($number -lt [int]::MinValue -or $number -gt [uint32]::MaxValue) { return $null }
        return $number
    }
    $oidPattern = '\A(?:[01]\.(?:[0-9]|[1-3][0-9])|2\.(?:0|[1-9][0-9]*))(?:\.(?:0|[1-9][0-9]*))*\z'
    $authenticationOids = @('2.5.29.37.0', '1.3.6.1.5.5.7.3.2', '1.3.6.1.4.1.311.20.2.2', '1.3.6.1.5.2.3.4')
    $configuration = Get-MtAdPkiConfiguration
    foreach ($name in $configuration.EnrollmentTemplates) {
        $templates = @($configuration.CertificateTemplates | Where-Object { $_.name -eq $name })
        if ($templates.Count -ne 1) { throw "Published certificate template '$name' could not be resolved uniquely." }
        $template = $templates[0]
        # An observed empty EKU means any purpose. A missing projection is a collection error.
        $values = Get-MtPkiProperty -InputObject $template -Name 'pKIExtendedKeyUsage' -AllowNull
        if ($values -is [byte[]]) { $values = ,$values }
        $eku = @(foreach ($value in $values) {
            $oid = [string](ConvertFrom-MtLdapValue -Value $value)
            if ($oid -notmatch $oidPattern) { throw "Invalid EKU evidence for published certificate template '$name'." }
            $oid
        })
        $enrollmentFlags = & $readNumber $template.'msPKI-Enrollment-Flag'
        $signatures = & $readNumber $template.'msPKI-RA-Signature' -SignatureCount
        # A known gate is sufficient even if the other gate could not be measured.
        $gated = if (($null -ne $enrollmentFlags -and ($enrollmentFlags -band 2)) -or $signatures -gt 0) {
            $true
        } elseif ($null -ne $enrollmentFlags -and $null -ne $signatures) {
            $false
        } else { $null }
        [pscustomobject]@{
            Name = $template.name
            Id = $template.distinguishedName
            EnrollmentFlags = $enrollmentFlags
            PrivateKeyFlags = & $readNumber $template.'msPKI-Private-Key-Flag'
            AuthorizedSignatures = $signatures
            IssuanceGated = $gated
            Eku = $eku
            Authentication = $eku.Count -eq 0 -or @($eku | Where-Object { $_ -in $authenticationOids }).Count -gt 0
            Raw = $template
        }
    }
}
