function Test-MtBackupIgnoredError {
    <#
    .SYNOPSIS
    Internal: Returns whether a failed child read is one the catalogue says means "not configured".

    .DESCRIPTION
    A catalogue child's ignoreErrors lists error codes or messages. An entry matches when it is the HTTP status
    (such as 404), the Graph error code (such as ResourceNotFound), or text found in the error message, ignoring case.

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

        # The child's ignoreErrors.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]] $IgnoreError
    )

    foreach ($pattern in @($IgnoreError | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        if ($ErrorInfo.Status -and $pattern -eq [string]$ErrorInfo.Status) { return $true }
        if ($ErrorInfo.Code -and $pattern -eq $ErrorInfo.Code) { return $true }
        if ($ErrorInfo.Text -and $ErrorInfo.Text.IndexOf($pattern, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    }
    return $false
}
