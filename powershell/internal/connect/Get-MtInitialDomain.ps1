function Get-MtInitialDomain {
    <#
    .SYNOPSIS
    Returns the tenant's initial domain (contoso.onmicrosoft.com) from Microsoft Graph, or $null when Graph
    is not connected or does not say.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if (-not (Test-MtConnection Graph)) { return $null }
    try {
        $organization = Invoke-MtGraphRequest -RelativeUri 'organization' -ErrorAction Stop | Select-Object -First 1
        return [string](@($organization.verifiedDomains | Where-Object { $_.isInitial }) | Select-Object -First 1).name
    } catch {
        Write-Verbose "Maester could not read the initial domain from Microsoft Graph: $($_.Exception.Message)"
        return $null
    }
}
