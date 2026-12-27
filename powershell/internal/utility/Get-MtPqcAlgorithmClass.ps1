function Get-MtPqcAlgorithmClass {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $Oid
    )

    # NIST CSOR assigns .17-.19 to ML-DSA and .20-.31 to SLH-DSA signatures.
    if ($Oid -match '^2\.16\.840\.1\.101\.3\.4\.3\.(17|18|19)$') { return 'ML-DSA (post-quantum signature)' }
    if ($Oid -match '^2\.16\.840\.1\.101\.3\.4\.3\.(2[0-9]|30|31)$') { return 'SLH-DSA (post-quantum signature)' }
    if ($Oid -match '^1\.2\.840\.113549\.1\.1\.' -or $Oid -match '^1\.2\.840\.10045\.' -or
        $Oid -match '^1\.2\.840\.10040\.' -or $Oid -in '1.3.101.112', '1.3.101.113', '1.3.101.110', '1.3.101.111') {
        return 'Classical (migration inventory)'
    }
    return 'Unclassified (manual review)'
}
