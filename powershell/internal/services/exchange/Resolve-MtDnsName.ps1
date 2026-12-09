function Resolve-MtDnsName {
    <#
    .SYNOPSIS
    Resolves MX, TXT or CNAME records on every platform, with the output shape of Resolve-DnsName.

    .DESCRIPTION
    The generated ORCA checks call Resolve-DnsName, which only exists on Windows. orca-fixups.psd1 points them
    here instead. On Windows this calls Resolve-DnsName. On macOS and Linux it uses Resolve-Dns from the
    DnsClient-PS module and returns objects with the Resolve-DnsName properties the checks read: Name, Type,
    TTL, Section, NameExchange and Preference (MX), Strings (TXT) and NameHost (CNAME).

    Answers of the requested type are returned. When there are none, the zone's SOA record from the authority
    section is returned, as Resolve-DnsName does. As with Resolve-DnsName, a failed query or a name that
    does not exist writes an error, so -ErrorAction Stop throws and -ErrorAction SilentlyContinue returns nothing.

    .PARAMETER Name
    The DNS name to query.

    .PARAMETER Type
    The record type: MX, TXT or CNAME.

    .PARAMETER Server
    An optional DNS server to query instead of the system resolver.

    .EXAMPLE
    Resolve-MtDnsName -Name contoso.com -Type MX

    Returns the MX records of contoso.com.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateSet('MX', 'TXT', 'CNAME')]
        [string]$Type,

        [string]$Server
    )

    if ($IsWindows) {
        $splat = @{ Name = $Name; Type = $Type; ErrorAction = 'Stop' }
        if ($Server) { $splat.Server = $Server }
        try {
            return Resolve-DnsName @splat
        } catch {
            Write-Error -ErrorRecord $_
            return
        }
    }

    if (-not (Get-Command -Name 'Resolve-Dns' -ErrorAction SilentlyContinue)) {
        Write-Error -Message 'Resolve-Dns is not available. On macOS and Linux, install the DnsClient-PS module: Install-Module DnsClient-PS -Scope CurrentUser'
        return
    }

    $splat = @{ Query = $Name; QueryType = $Type; ErrorAction = 'Stop' }
    if ($Server) { $splat.NameServer = $Server }
    try {
        $response = Resolve-Dns @splat
    } catch {
        # DnsClient throws on transport failures such as a timeout.
        Write-Error -Message "DNS $Type lookup for $Name failed: $($_.Exception.Message)"
        return
    }
    if ($response.HasError) {
        Write-Error -Message "DNS $Type lookup for $Name failed: $($response.ErrorMessage)"
        return
    }

    $answers = @($response.Answers | Where-Object { "$($_.RecordType)" -eq $Type })
    if ($answers.Count -eq 0) {
        # Resolve-DnsName returns the zone's SOA record from the authority section when a name has no record
        # of the requested type. The ORCA checks count any result as a mail domain, so return the same here
        # and get the same verdict on every platform.
        foreach ($soa in @($response.Authorities | Where-Object { "$($_.RecordType)" -eq 'SOA' })) {
            [pscustomobject][ordered]@{
                Name              = "$($soa.DomainName)".TrimEnd('.')
                Type              = 'SOA'
                TTL               = $soa.TimeToLive
                Section           = 'Authority'
                PrimaryServer     = "$($soa.MName)".TrimEnd('.')
                NameAdministrator = "$($soa.RName)".TrimEnd('.')
            }
        }
    }
    foreach ($answer in $answers) {
        $record = [ordered]@{
            Name    = "$($answer.DomainName)".TrimEnd('.')
            Type    = $Type
            TTL     = $answer.TimeToLive
            Section = 'Answer'
        }
        switch ($Type) {
            'MX' {
                $record.NameExchange = "$($answer.Exchange)".TrimEnd('.')
                $record.Preference = $answer.Preference
            }
            'TXT' {
                $record.Strings = [string[]]@($answer.Text)
            }
            'CNAME' {
                $record.NameHost = "$($answer.CanonicalName)".TrimEnd('.')
            }
        }
        [pscustomobject]$record
    }
}
