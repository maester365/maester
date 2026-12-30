function Get-MtBackupGraphError {
    <#
    .SYNOPSIS
    Internal: Describes a failed Graph read for a backup gap: its status code, Graph error code and the type status.

    .DESCRIPTION
    Reason is the status the manifest gives a type that failed this way:
    - notLicensed: the tenant has no licence for the feature, or the service is not set up in it ("Request not
      applicable to target tenant", a message that names a licence)
    - forbidden: 401 or 403, the connection lacks a permission or role
    - failed: anything else, including 404, throttling and server errors

    .EXAMPLE
    try { Invoke-MtGraphRequest -RelativeUri 'x' } catch { Get-MtBackupGraphError -ErrorRecord $_ }

    Returns Status, Code, Reason and Detail.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The ErrorRecord caught from Invoke-MtGraphRequest.
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord] $ErrorRecord
    )

    $exceptions = @($ErrorRecord.Exception, $ErrorRecord.Exception.InnerException) | Where-Object { $null -ne $_ }
    $texts = @($exceptions | ForEach-Object Message) + @($ErrorRecord.ErrorDetails.Message) | Where-Object { $_ }
    $text = $texts -join "`n"

    $status = 0
    foreach ($exception in $exceptions) {
        $codes = @()
        if ($exception.PSObject.Properties['Response'] -and $null -ne $exception.Response) { $codes += $exception.Response.StatusCode }
        if ($exception.PSObject.Properties['StatusCode']) { $codes += $exception.StatusCode }
        foreach ($code in $codes) {
            if ($null -eq $code) { continue }
            $number = 0
            if ($code -is [System.Enum]) { $status = [int]$code; break }
            if ([int]::TryParse([string]$code, [ref]$number)) { $status = $number; break }
        }
        if ($status) { break }
    }
    if (-not $status) {
        $names = @{ BadRequest = 400; Unauthorized = 401; Forbidden = 403; NotFound = 404; TooManyRequests = 429 }
        if ($text -match '\bstatus (?:code )?(\d{3})\b' -or $text -match 'HTTP/\d(?:\.\d)? (\d{3})\b') {
            $status = [int]$Matches[1]
        } elseif ($text -match '\b(BadRequest|Unauthorized|Forbidden|NotFound|TooManyRequests)\b') {
            $status = $names[$Matches[1]]
        }
    }

    $code = $null
    if ($text -match '"code"\s*:\s*"([^"]+)"') {
        $code = $Matches[1]
    } elseif ($text -match 'failed with status \d{3} \(([^)]+)\)') {
        $code = $Matches[1]
    }

    $licencePattern = 'licen[cs]e|not licensed|Request not applicable to target tenant|not provisioned|TenantNotLicensed|SubscriptionNotFound'
    $reason = if ($text -match $licencePattern) {
        'notLicensed'
    } elseif ($status -in 401, 403) {
        'forbidden'
    } else {
        'failed'
    }

    $firstLine = (@($exceptions | ForEach-Object Message | Where-Object { $_ }) | Select-Object -First 1) -split "`n" | Select-Object -First 1
    $parts = @()
    if ($status) { $parts += [string]$status }
    if ($code) { $parts += $code }
    $detail = (($parts -join ' ') + ': ' + $firstLine).TrimStart(':', ' ')
    if ($detail.Length -gt 500) { $detail = $detail.Substring(0, 500) }

    # Intune answers a read of an object that does not exist with 400 ResourceNotFound rather than 404.
    $notFound = $status -eq 404 -or ($status -eq 400 -and $code -eq 'ResourceNotFound')

    [pscustomobject]@{
        Status = $status
        NotFound = $notFound
        Code   = $code
        Reason = $reason
        Detail = $detail
        Text   = $text
    }
}
