function Get-MtActivityBasedTimeout {
    <#
    .SYNOPSIS
        Returns the web session idle timeout that the tenant's activity-based timeout policy sets.

    .DESCRIPTION
        The idle session timeout in the Microsoft 365 admin center (Settings > Org settings > Security & privacy >
        Idle session timeout) is stored as an activity-based timeout policy in Microsoft Entra ID. Its definition is a
        JSON string whose WebSessionIdleTimeout value is a time span, such as 03:00:00. Only the policy marked
        isOrganizationDefault applies. Its default entry sets the timeout for Microsoft 365 web apps.

        Returns an object with Timeout (a [timespan], or $null when no policy sets a timeout) and PolicyName (the
        display name of the policy that was read, or $null when there is none).

    .EXAMPLE
        (Get-MtActivityBasedTimeout).Timeout

        Returns the idle timeout as a time span, or $null when none is set.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ()

    $policy = Invoke-MtGraphRequest -RelativeUri 'policies/activityBasedTimeoutPolicies' |
        Where-Object { $_.isOrganizationDefault -eq $true } |
        Select-Object -First 1

    $timeout = $null
    foreach ($json in $policy.definition) {
        $definition = $json | ConvertFrom-Json
        $default = $definition.ActivityBasedTimeoutPolicy.ApplicationPolicies |
            Where-Object { $_.ApplicationId -eq 'default' } |
            Select-Object -First 1
        if ($default.WebSessionIdleTimeout) {
            $timeout = [timespan]::Parse($default.WebSessionIdleTimeout)
            break
        }
    }

    [pscustomobject]@{
        Timeout    = $timeout
        PolicyName = $policy.displayName
    }
}
