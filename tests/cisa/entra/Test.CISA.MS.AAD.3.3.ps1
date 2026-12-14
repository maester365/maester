function Test-MtCisaAuthenticatorContext {
    <#
    .SYNOPSIS
    Checks if the Authentication Methods policy for Microsoft Authenticator is set appropriately

    .DESCRIPTION
    If Microsoft Authenticator is enabled, it SHALL show login context information with Authenticator OTP disabled.

    .EXAMPLE
    Test-MtCisaAuthenticatorContext

    Returns true if the Authentication Methods policy for Microsoft Authenticator is set appropriately

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaAuthenticatorContext
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.3.3',
        Title = 'If Microsoft Authenticator is enabled, it SHALL show login context information with Authenticator OTP disabled.',
        Product = 'entra',
        Feature = 'authentication-methods',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1110', 'T1621'),
        Control = 'cisa-scuba:MS.AAD.3.3',
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'soulemike',
        Contributor = ('thomas-s-schmidt', 'JeremyFinney-lgtm', 'earbona23', 'julien-ly')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    $result = Get-MtAuthenticationMethodPolicyConfig
    if (-not $result) {
        throw 'No authentication method configurations were returned; cannot determine whether Microsoft Authenticator is enabled.'
    }

    $authenticatorPolicy = $result | Where-Object { $_.id -eq 'MicrosoftAuthenticator' }
    if (-not $authenticatorPolicy -or $authenticatorPolicy.state -ne "enabled") {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    if (@(Get-MtCisaPhishingResistantPolicy -EmergencyAccessAccounts $EmergencyAccessAccounts).Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    $policies = $result | Where-Object {`
        $_.id -eq "MicrosoftAuthenticator" -and `
        $_.state -eq "enabled" -and `
        $_.includeTargets.Id -contains "all_users" -and `
        $_.isSoftwareOathEnabled -eq $false -and `
        $_.featureSettings.displayAppInformationRequiredState.state -eq "enabled" -and `
        $_.featureSettings.displayAppInformationRequiredState.includeTarget.id -contains "all_users" -and `
        $_.featureSettings.displayLocationInformationRequiredState.state -eq "enabled" -and `
        $_.featureSettings.displayLocationInformationRequiredState.includeTarget.id -contains "all_users" }

    $testResult = (($policies|Measure-Object).Count -ge 1)

    $link = "https://entra.microsoft.com/#view/Microsoft_AAD_IAM/AuthenticationMethodsMenuBlade/~/AdminAuthMethods/fromNav/Identity"
    $resultFail = "❌ Fail"
    $resultPass = "✅ Pass"

    if ($testResult) {
        $testResultMarkdown = "Well done. The [Microsoft Authenticator policy]($link) displays application and location context for all users with Authenticator software OTP disabled.`n`n"
    } else {
        $testResultMarkdown = "Your tenant does not have the [Authentication Methods]($link) policy for Microsoft Authenticator set appropriately or migration to Authentication Methods is not complete.`n`n"
    }
    $testResultMarkdown += "**Data source:** Microsoft Graph authentication methods policy.`n`n"

    $checks = @{
        MethodEnabled    = if($authenticatorPolicy.state -eq "enabled"){$resultPass}else{$resultFail}
        MethodTarget     = if($authenticatorPolicy.includeTargets.Id -contains "all_users"){$resultPass}else{$resultFail}
        OtpDisabled      = if($authenticatorPolicy.isSoftwareOathEnabled -eq $false){$resultPass}else{$resultFail}
        ContextEnabled   = if($authenticatorPolicy.featureSettings.displayAppInformationRequiredState.state -eq "enabled"){$resultPass}else{$resultFail}
        ContextTarget    = if($authenticatorPolicy.featureSettings.displayAppInformationRequiredState.includeTarget.id -contains "all_users"){$resultPass}else{$resultFail}
        LocationEnabled  = if($authenticatorPolicy.featureSettings.displayLocationInformationRequiredState.state -eq "enabled"){$resultPass}else{$resultFail}
        LocationTarget   = if($authenticatorPolicy.featureSettings.displayLocationInformationRequiredState.includeTarget.id -contains "all_users"){$resultPass}else{$resultFail}
    }

    $testResultMarkdown += "| Setting | Result |`n"
    $testResultMarkdown += "| --- | --- |`n"
    $testResultMarkdown += "| Microsoft Authenticator state | $($checks.MethodEnabled) |`n"
    $testResultMarkdown += "| Included Targets | $($checks.MethodTarget) |`n"
    $testResultMarkdown += "| Microsoft Authenticator software OTP (not Email OTP) disabled | $($checks.OtpDisabled) |`n"
    $testResultMarkdown += "| Show application name in push and passwordless notifications status | $($checks.ContextEnabled) | `n"
    $testResultMarkdown += "| Show application name in push and passwordless notifications included target | $($checks.ContextTarget) | `n"
    $testResultMarkdown += "| Show geographic location in push and passwordless notifications status | $($checks.LocationEnabled) | `n"
    $testResultMarkdown += "| Show geographic location in push and passwordless notifications included target | $($checks.LocationTarget) | `n"

    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
