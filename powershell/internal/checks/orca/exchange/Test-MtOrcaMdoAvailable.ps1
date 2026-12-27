function Test-MtOrcaMdoAvailable {
    <#
    .SYNOPSIS
    Says whether the connected Exchange Online organization has Microsoft Defender for Office 365, as ORCA
    decides it.

    .DESCRIPTION
    Upstream ORCA looks for the Get-AtpPolicyForO365 cmdlet, which the Exchange Online module imports only for
    an organization with Defender for Office 365. Over REST there is no imported cmdlet, so Maester reads the
    policy instead: the service answers only when the organization has it. Used by Get-ORCACollection (through a
    fixup in build/orca/orca-fixups.psd1).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (Get-MtServiceConnection -Service ExchangeOnline) {
        try {
            $null = Get-MtExo -Request AtpPolicyForO365 -WarningAction SilentlyContinue
            return $true
        } catch {
            # Only the service's own refusal means the organization has no Defender for Office 365. A timeout,
            # throttling or a server error is a failed read, which the run reports instead of caching an
            # ORCA collection without the Defender settings.
            $status = 0
            $exception = $_.Exception
            while ($exception) {
                if ($exception.Data -and $exception.Data.Contains('StatusCode')) { $status = [int]$exception.Data['StatusCode']; break }
                $exception = $exception.InnerException
            }
            if (-not $status -and $_.Exception.Message -match 'failed over REST \((\d{3})\)') { $status = [int]$Matches[1] }
            if ($status -lt 400 -or $status -ge 500 -or $status -in 401, 408, 429) { throw }
            Write-Verbose "Defender for Office 365 not detected over REST: $($_.Exception.Message)"
            return $false
        }
    }
    return [bool](Get-Command Get-AtpPolicyForO365 -ErrorAction SilentlyContinue)
}
