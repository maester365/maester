function Get-MtTestCheckpointHash {
    <#
    .SYNOPSIS
    Internal: Returns a hash of a planned test, so a saved result is used only for the same test.

    .DESCRIPTION
    Covers the parameters and the timeout of the test, the content of its file when it does not ship with Maester
    (the version of Maester is part of the checkpoint's fingerprint), the pack it comes from, and the family instance. A test
    of GitHub or Active Directory is also tied to the organization or domain the session is connected to: those
    connections can change while the Microsoft Graph connection, which the fingerprint has, stays the same.

    .EXAMPLE
    Get-MtTestCheckpointHash -PlanRow $row -FileHash @{}

    Returns the hash of a test.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The row of the plan.
        [Parameter(Mandatory)]
        [object] $PlanRow,

        # The family instance, if any.
        [Parameter()]
        [AllowNull()]
        [object] $Instance,

        # The hashes of the files read so far, by path.
        [Parameter(Mandatory)]
        [hashtable] $FileHash
    )

    $test = $PlanRow.Test
    $file = $null
    if (-not $test.BuiltIn -and $test.File) {
        if (-not $FileHash.ContainsKey($test.File)) { $FileHash[$test.File] = [string](Get-FileHash -LiteralPath $test.File -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash }
        $file = $FileHash[$test.File]
    }
    $services = @($test.Service)
    $target = @(
        if ($services -contains 'GitHub') { [string](Get-ObjectProperty $__MtSession.GitHubConnection 'Organization') }
        if ($services -contains 'ActiveDirectory') { [string](Get-ObjectProperty $__MtSession.ADConnection 'ResolvedDomain') }
    )
    $text = ConvertTo-Json -Depth 5 -Compress -WarningAction SilentlyContinue -InputObject ([ordered]@{
            parameters = @($PlanRow.EffectiveParameters); timeout = $PlanRow.TimeoutSeconds; file = $file
            package = $(if ($test.PSObject.Properties['Package']) { $test.Package }); instance = $Instance; target = $target
        })
    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
}
