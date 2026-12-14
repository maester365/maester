function Test-MtCisaTeamsIsUSGovernment {
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $configuredCloud = $null
    if ($__MtSession.MaesterConfig -and
        $__MtSession.MaesterConfig.PSObject.Properties['Environment'] -and
        $__MtSession.MaesterConfig.Environment.PSObject.Properties['Cloud']) {
        $configuredCloud = [string]$__MtSession.MaesterConfig.Environment.Cloud
    }
    if ($configuredCloud -in @('GCC', 'GCCHigh', 'DoD')) {
        return $true
    }

    $context = Get-MgContext -ErrorAction SilentlyContinue
    return ($context.Environment -in @('USGov', 'USGovDoD') -or
        $__MtSession.TeamsEnvironmentName -in @('TeamsGCCH', 'TeamsDOD'))
}
