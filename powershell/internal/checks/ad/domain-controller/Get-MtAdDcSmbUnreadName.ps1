function Get-MtAdDcSmbUnreadName {
    <#
    .SYNOPSIS
    Lists the domain controllers whose SMB server configuration wasn't read, for AD-DC-02 and AD-DC-03.

    .DESCRIPTION
    The SmbConfigurations collector leaves out a domain controller it couldn't read, so the checks compare
    the configurations they got with the domain controller list.

    A configuration's DCName matches a domain controller by its DNS host name, or by its short name: its
    name or the first label of its DNS host name. The comparison ignores case. A DCName that is a DNS host
    name matches a short name only for a domain controller that has no DNS host name, so two different DNS
    host names never match. A short name that two domain controllers share matches neither of them: those
    domain controllers only match on their DNS host name.

    Returns the DNS host name, or the name when there is none, of each domain controller that no
    configuration matches. The SmbConfigurations and DomainControllers categories come from
    Get-MtADDomainState, which returns the state the calling check already collected in this session.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $adState = Get-MtADDomainState -Categories @('SmbConfigurations')
    if ($null -eq $adState) { return }

    $domainControllers = @(@($adState.DomainControllers) | Where-Object { $_.DnsHostName -or $_.Name })
    $readNames = @(@($adState.SmbConfigurations) | ForEach-Object { [string]$_.DCName } | Where-Object { $_ })

    # The short names of each domain controller: its name and the first label of its DNS host name.
    $shortNamesByDC = @($domainControllers | ForEach-Object {
            , @(@([string]$_.Name, ([string]$_.DnsHostName -split '\.')[0]) | Where-Object { $_ } | Sort-Object -Unique)
        })
    $allShortNames = @($shortNamesByDC | ForEach-Object { $_ })

    for ($index = 0; $index -lt $domainControllers.Count; $index++) {
        $dnsHostName = [string]$domainControllers[$index].DnsHostName
        # A short name that another domain controller shares can't tell the two apart.
        $ownShortNames = @($shortNamesByDC[$index] | Where-Object { $shortName = $_; @($allShortNames -eq $shortName).Count -eq 1 })

        $isRead = $false
        foreach ($readName in $readNames) {
            if ($dnsHostName -and $readName -eq $dnsHostName) { $isRead = $true; break }
            # A DNS host name compares by its first label only with a domain controller that has no DNS host name.
            $readShortName = $null
            if (-not $readName.Contains('.')) {
                $readShortName = $readName
            }
            elseif (-not $dnsHostName) {
                $readShortName = ($readName -split '\.')[0]
            }
            if ($readShortName -and $ownShortNames -contains $readShortName) { $isRead = $true; break }
        }

        if (-not $isRead) {
            if ($dnsHostName) { $dnsHostName } else { [string]$domainControllers[$index].Name }
        }
    }
}
