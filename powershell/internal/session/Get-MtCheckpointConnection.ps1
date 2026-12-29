function Get-MtCheckpointConnection {
    <#
    .SYNOPSIS
    Internal: Returns what the session is connected to for a service, and as whom, so a saved step is used only with the same connection.

    .DESCRIPTION
    The Microsoft Graph connection is part of every checkpoint's fingerprint (Get-MtCheckpointFingerprint). The other
    services have connections of their own, which can change while that one stays the same. Each line names the target
    and the account or app: never a token or another credential. A service with no connection gives nothing. The
    MicrosoftTeams and PnP.PowerShell modules do not say which account they are connected with, so with one of them
    imported each call gives another line, and a saved step of that service is not used.

    .EXAMPLE
    Get-MtCheckpointConnection -Service GitHub

    Returns the address, organization and account of the GitHub connection.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # Service names as a test declares them. Fabric and PowerPlatform are part of Azure too.
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]] $Service
    )

    # Who a token is for: its tenant, and the object ID of the user or app.
    $tokenIdentity = {
        param([object] $Token)
        if ($Token -isnot [securestring]) { return }
        $claims = ConvertFrom-MtJwtPayload -Token (ConvertFrom-SecureString -SecureString $Token -AsPlainText)
        if ($claims) { "$($claims.tid) $($claims.oid) $($claims.appid)" }
    }

    foreach ($name in $Service) {
        switch ($name) {
            'GitHub' {
                $connection = $__MtSession.GitHubConnection
                "GitHub $(Get-ObjectProperty $connection 'ApiBaseUri') $(Get-ObjectProperty $connection 'Organization') $(Get-ObjectProperty $connection 'TokenLogin')"
            }
            'ActiveDirectory' {
                "ActiveDirectory $(Get-ObjectProperty $__MtSession.ADConnection 'ResolvedDomain') $(if ($__MtSession.ADCredential) { $__MtSession.ADCredential.UserName } else { [Environment]::UserName })"
            }
            'AzureDevOps' {
                try {
                    if (Get-Command -Name Get-ADOPSConnection -ListImported -ErrorAction Ignore) {
                        $connection = Get-ADOPSConnection
                        "AzureDevOps $(Get-ObjectProperty $connection 'Organization') $(Get-ObjectProperty $connection 'Identity')"
                    }
                } catch { Write-Verbose "Checkpoint: the Azure DevOps connection could not be read: $($_.Exception.Message)" }
            }
            { $_ -in 'Azure', 'PowerPlatform', 'Fabric' } {
                if ($name -eq 'Azure') {
                    try {
                        if (Get-Command -Name Get-AzContext -ListImported -ErrorAction Ignore) {
                            $context = Get-AzContext -ErrorAction Stop
                            if ($context) { "Azure $($context.Environment.ResourceManagerUrl) $($context.Tenant.Id) $($context.Account.Id)" }
                        }
                    } catch { Write-Verbose "Checkpoint: the Azure connection could not be read: $($_.Exception.Message)" }
                }
                foreach ($kind in 'PowerPlatform', 'Fabric') {
                    if ($name -notin 'Azure', $kind) { continue }
                    $connection = $__MtSession["${kind}Connection"]
                    if ($connection) { "$kind $(Get-ObjectProperty $connection 'TenantId') $(& $tokenIdentity (Get-ObjectProperty $connection 'AccessToken'))" }
                }
            }
            { $_ -in 'ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline' } {
                if ($__MtSession.ServiceTokens -and $__MtSession.ServiceTokens[$name]) {
                    $connection = $__MtSession.ServiceTokens[$name]
                    "$name $($connection.Organization) $(& $tokenIdentity $connection.AccessToken)"
                }
                $module = @{ Teams = 'MicrosoftTeams'; SharePointOnline = 'PnP.PowerShell' }[$name]
                if ($module -and (Test-MtModuleImported $module)) { "$name $([guid]::NewGuid())" }
                if ($name -in 'ExchangeOnline', 'SecurityCompliance') {
                    try {
                        if (Get-Command -Name Get-ConnectionInformation -ListImported -ErrorAction Ignore) {
                            foreach ($connection in Get-ConnectionInformation) {
                                "$name $(Get-ObjectProperty $connection 'TenantID') $(Get-ObjectProperty $connection 'UserPrincipalName') $(Get-ObjectProperty $connection 'AppId')"
                            }
                        }
                    } catch { Write-Verbose "Checkpoint: the $name connection could not be read: $($_.Exception.Message)" }
                }
            }
        }
    }
}
