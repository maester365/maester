function Test-MtDnsClientAvailable {
    <#
    .SYNOPSIS
    Returns whether Resolve-Dns from the DnsClient-PS module can be called.

    .DESCRIPTION
    On macOS and Linux, Resolve-MtDnsName and Resolve-MtDnsTxtRecord look up DNS records with Resolve-Dns from
    the DnsClient-PS module. This checks whether that command is available, in one place that tests can mock
    instead of Get-Command.

    .EXAMPLE
    Test-MtDnsClientAvailable

    Returns $true when Resolve-Dns can be called, otherwise $false.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return [bool](Get-Command -Name 'Resolve-Dns' -ErrorAction SilentlyContinue)
}
