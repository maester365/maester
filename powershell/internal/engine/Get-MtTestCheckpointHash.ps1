function Get-MtTestCheckpointHash {
    <#
    .SYNOPSIS
    Internal: Returns a hash of a planned test, so a saved result is used only for the same test.

    .DESCRIPTION
    Covers the parameters and the timeout of the test, the content of its file when it does not ship with Maester
    (the version of Maester is part of the checkpoint's fingerprint), the pack it comes from, and the family instance. It
    is also tied to what the session is connected to for the services the test reads, and as whom
    (Get-MtCheckpointConnection). A test whose parameters or instance are nested too deep to compare gets a hash that
    no other run gives, so it runs again.

    .EXAMPLE
    Get-MtTestCheckpointHash -PlanRow $row -FileHash @{} -Connection @{}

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
        [hashtable] $FileHash,

        # The connections read so far, by service.
        [Parameter(Mandatory)]
        [hashtable] $Connection
    )

    $test = $PlanRow.Test
    $file = $null
    if (-not $test.BuiltIn -and $test.File) {
        if (-not $FileHash.ContainsKey($test.File)) { $FileHash[$test.File] = [string](Get-FileHash -LiteralPath $test.File -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash }
        $file = $FileHash[$test.File]
    }
    $target = @(foreach ($service in @($test.Service | Where-Object { $_ })) {
            if (-not $Connection.ContainsKey($service)) { $Connection[$service] = [string[]]@(Get-MtCheckpointConnection -Service $service) }
            $Connection[$service]
        })
    $text = ConvertTo-Json -Depth 12 -Compress -WarningAction SilentlyContinue -WarningVariable cut -InputObject ([ordered]@{
            parameters = @($PlanRow.EffectiveParameters); timeout = $PlanRow.TimeoutSeconds; file = $file
            package = $(if ($test.PSObject.Properties['Package']) { $test.Package }); instance = $Instance; target = $target
        })
    $json = [System.Text.Json.JsonDocument]::Parse($text)
    try { $text = ConvertTo-MtSortedJson -Element $json.RootElement } finally { $json.Dispose() }
    # Below that depth, two different values can read the same.
    if ($cut) { $text += [guid]::NewGuid() }
    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
}
