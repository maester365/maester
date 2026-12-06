function Register-MtDiscoveredFramework {
    <#
    .SYNOPSIS
    Keeps the frameworks that discovery selected from custom and pack suites, so that the run's result can list them.

    .DESCRIPTION
    Discovery reads the frameworks of every suite it finds (Get-MtFrameworkIndex). The frameworks shipped with
    Maester are listed in a result's Frameworks (Get-MtResultFramework) from Get-MtBuiltInFramework; a framework
    declared by a custom suite or a Maester Pack is known only to the discovery that read it. This keeps, for the
    current run ($__MtSession, reset by Clear-ModuleVariable), the framework the index selected for each key: the
    one the tests' Benchmark comes from. A key whose framework is not valid (no file, or problems) is removed, so a
    run never lists a catalogue that its own discovery rejected.
    #>
    [CmdletBinding()]
    param(
        # The frameworks the index selected (the ByKey values of Get-MtFrameworkIndex), without the shipped ones.
        [Parameter()] [AllowNull()] [AllowEmptyCollection()] [object[]] $Framework = @()
    )

    if ($null -eq $__MtSession.DiscoveredFramework) {
        $__MtSession.DiscoveredFramework = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    }
    foreach ($candidate in @($Framework | Where-Object { $null -ne $_ })) {
        if (-not $candidate.Key) { continue }
        $key = [string]$candidate.Key
        # A framework without a file or with problems gives no Benchmark either, so the result does not list it.
        if (-not $candidate.File -or -not $candidate.IsValid) {
            $null = $__MtSession.DiscoveredFramework.Remove($key)
            continue
        }
        $__MtSession.DiscoveredFramework[$key] = $candidate
    }
}
