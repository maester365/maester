function Receive-MtBackupServiceRead {
    <#
    .SYNOPSIS
    Internal: Waits for the background read of one cmdlet entry (Start-MtBackupServiceRead) and puts its pages in the
    session cache.

    .DESCRIPTION
    The pages go into the session cache under the key Invoke-MtServiceCommand uses, so the read that follows
    (Read-MtBackupServiceType) is answered from them. A read that failed puts nothing in the cache and returns its
    error, so the type reports it without asking the service a second time. Returns $null when the read succeeded or
    the entry has no background read.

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
        $pages = if ($output.Count -gt 0) { [string[]]@($output[0]) } else { [string[]]@() }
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
