function Register-MtDiscoveredFramework {
    <#
    .SYNOPSIS
    Keeps the frameworks that discovery found in custom and pack suites, so that a result can list them.

    .DESCRIPTION
    Discovery reads the frameworks of every suite it finds (Get-MtFrameworkIndex). The frameworks shipped with
    Maester are listed in a result's Frameworks (Get-MtResultFramework) from Get-MtBuiltInFramework; a framework
    declared by a custom suite or a Maester Pack is known only to the discovery that read it. This keeps each valid
    one by its key for the session, so that the report can show its name, version and requirements. A later
    discovery that reads the same key replaces it.
    #>
    [CmdletBinding()]
    param(
        # Frameworks read by discovery (the All list of Get-MtFrameworkIndex).
        [Parameter()] [AllowNull()] [AllowEmptyCollection()] [object[]] $Framework = @()
    )

    if ($null -eq $script:__MtDiscoveredFramework) {
        $script:__MtDiscoveredFramework = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    }
    foreach ($candidate in @($Framework | Where-Object { $null -ne $_ })) {
        # A framework without a file or with problems gives no Benchmark either, so a result does not list it.
        if (-not $candidate.Key -or -not $candidate.File -or -not $candidate.IsValid) { continue }
        $script:__MtDiscoveredFramework[[string]$candidate.Key] = $candidate
    }
}
