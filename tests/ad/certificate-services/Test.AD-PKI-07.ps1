function Test-MtAdCaCertificateValidity {
    <#
    .SYNOPSIS
    Published Enterprise CA certificates should be currently valid with renewal time remaining.
    .DESCRIPTION
    Published Enterprise CA certificates have renewal time remaining.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'AD-PKI-07',
        Title = 'Published Enterprise CA certificates should be currently valid with renewal time remaining.',
        Product = 'ad',
        Feature = 'certificate-services',
        Area = 'infrastructure',
        ResourceType = 'CertificateAuthority',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'None',
        Control = 'nist-800-53-r5:SC-17',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:Configuration/*:ReadProperty',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Flag certificates that expire within this many days.
        [ValidateRange(0, 3650)]
        [int] $ExpiringWithinDays = 30
    )

    $records = @(Get-MtAdCaCertificate)
    $rows = @(foreach ($record in $records) {
        $cert = $record.Certificate
        $now = [DateTimeOffset]::UtcNow
        $observed = "$($cert.NotBefore.ToString('u')) to $($cert.NotAfter.ToString('u'))"
        $compliant = $cert.NotBefore -le $now -and $cert.NotAfter -gt $now.AddDays($ExpiringWithinDays)
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Currently valid and more than $ExpiringWithinDays days remaining"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Published Enterprise CA certificates have renewal time remaining.'
}
