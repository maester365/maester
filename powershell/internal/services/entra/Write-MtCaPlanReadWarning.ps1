function Write-MtCaPlanReadWarning {
    <#
    .SYNOPSIS
    Internal: Decides whether a failed policy plans read can fall back to standalone policies, and warns once if so.

    .DESCRIPTION
    Policy plans are a preview API. A caller without a supported role, or a cloud where the preview isn't available,
    gets 400, 401, 403 or 404 from the plans endpoint even though the standalone policies can be read. For those
    errors this warns once per run that plan rules were not evaluated and returns $true, so the caller carries on
    with the standalone policies instead of every Conditional Access check failing. Throttling, server errors and
    malformed plans or rules return $false, and the caller rethrows, so a transient failure is never reported as a
    tenant without plans.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The ErrorRecord caught from reading the policy plans.
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    if (-not (Test-MtGraphUnavailableError -ErrorRecord $ErrorRecord)) { return $false }
    if (-not $__MtSession.CaPlanReadWarning) {
        $__MtSession.CaPlanReadWarning = "Conditional Access policy plans (preview) could not be read, so Conditional Access checks evaluated standalone policies only and did not include plan rules. Reading plans needs a supported Entra role, such as Conditional Access Administrator, Global Reader or Security Reader, and a cloud where the preview is available. Graph returned: $($ErrorRecord.Exception.Message)"
        Write-Warning -Message $__MtSession.CaPlanReadWarning
    }
    return $true
}
