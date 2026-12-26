function Test-MtBackupIgnoredError {
    <#
    .SYNOPSIS
    Internal: Returns whether a failed read is one the catalogue says means "not configured".

    .DESCRIPTION
    The ignoreErrors of a catalogue child or source lists error codes or messages. An entry of the form
    '<status> <code>' (such as '404 NotFound') matches only when both the HTTP status and the Graph error code are
    those. Any other entry matches when it is the HTTP status (such as 404), the Graph error code (such as
    ResourceNotFound), or text found in the error message. Codes and text are compared ignoring case.

    .EXAMPLE
    Test-MtBackupIgnoredError -ErrorInfo (Get-MtBackupGraphError -ErrorRecord $_) -IgnoreError '404'

    Returns $true for a 404.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The error, from Get-MtBackupGraphError.
        [Parameter(Mandatory)]
        [object] $ErrorInfo,

        # The ignoreErrors of the child or source.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]] $IgnoreError
    )

    foreach ($pattern in @($IgnoreError | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        if ($pattern -match '^\s*(\d{3})\s+(\S+)\s*$') {
            # Status and code: both must match, so a 404 with another code is still a gap.
            if ([string]$ErrorInfo.Status -eq $Matches[1] -and $ErrorInfo.Code -and $ErrorInfo.Code -eq $Matches[2]) { return $true }
            continue
        }
        if ($ErrorInfo.Status -and $pattern -eq [string]$ErrorInfo.Status) { return $true }
        if ($ErrorInfo.Code -and $pattern -eq $ErrorInfo.Code) { return $true }
        if ($ErrorInfo.Text -and $ErrorInfo.Text.IndexOf($pattern, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    }
    return $false
}
