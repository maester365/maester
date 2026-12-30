function Receive-MtBackupServiceRead {
    <#
    .SYNOPSIS
    Internal: Waits for the background read of one cmdlet entry (Start-MtBackupServiceRead) and puts its pages in the
    session cache.

    .DESCRIPTION
    The pages go into the session cache under the key Invoke-MtServiceCommand uses, so the read that follows
    (Read-MtBackupServiceType) is answered from them. A read that failed puts nothing in the cache and returns its
    error, so the type reports it without asking the service a second time. A read that ended with no pages and no
    error puts nothing in the cache either, so Read-MtBackupServiceType asks the service itself. Returns $null when
    the read succeeded, returned nothing or the entry has no background read.

    .EXAMPLE
    $failure = Receive-MtBackupServiceRead -Handle $reads -Type 'exchange/remote-domain'

    Waits for the remote domains, if they are still being read.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.ErrorRecord])]
    param(
        # The handle from Start-MtBackupServiceRead.
        [Parameter()]
        [AllowNull()]
        [hashtable] $Handle,

        # The catalogue type.
        [Parameter(Mandatory)]
        [string] $Type
    )

    if (-not $Handle -or -not $Handle.Reads.ContainsKey($Type)) { return $null }
    $read = $Handle.Reads[$Type]
    $null = $Handle.Reads.Remove($Type)
    try {
        $output = $read.PowerShell.EndInvoke($read.Async)
        $pages = [string[]]@(if ($output.Count -gt 0) { $output[0] | Where-Object { $_ } })
        if ($pages.Count -eq 0) {
            # A read that succeeds has at least one page, so this one did not finish. Cached, it would fail the type.
            Write-Verbose "Backup: the background read of $Type returned nothing. It is read again."
            return $null
        }
        if (-not $__MtSession.ServiceCache) { $__MtSession.ServiceCache = @{} }
        $__MtSession.ServiceCache[$read.Key] = $pages
        return $null
    } catch {
        # EndInvoke wraps the transport's error; the inner one is what the transport threw.
        $exception = $_.Exception
        while ($exception -is [System.Management.Automation.MethodInvocationException] -and $exception.InnerException) { $exception = $exception.InnerException }
        if ($exception -is [System.Management.Automation.RuntimeException] -and $exception.ErrorRecord -and $exception.ErrorRecord.Exception -and
            $exception.ErrorRecord.Exception -isnot [System.Management.Automation.RuntimeException]) {
            $exception = $exception.ErrorRecord.Exception
        }
        return [System.Management.Automation.ErrorRecord]::new($exception, 'BackupServiceReadFailed', [System.Management.Automation.ErrorCategory]::ReadError, $Type)
    } finally {
        $read.PowerShell.Dispose()
    }
}
