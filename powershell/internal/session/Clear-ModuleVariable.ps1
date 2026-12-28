function Clear-ModuleVariable {
    <#
    .SYNOPSIS
    Resets all module variables to their default values.

    .DESCRIPTION
    Variables like $MtGraphCache and $MtGraphBaseUri are module-level variables that are cached
    during the running of a test for performance reasons.

    This function will be called for each fresh run of Invoke-Maester.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Module variables used in other functions.')]
    param()

    Clear-MtGraphCache
    $__MtSession.GraphBaseUri = $null
    $__MtSession.TestResultDetail = @{}
    $__MtSession.NativeTestInfo = @{}
    $__MtSession.NativeReturnValue = @{}
    $__MtSession.SettingRead = @{}
    $__MtSession.DiscoveredFramework = $null
    $__MtSession.MaesterConfig = $null
    $__MtSession.ConnectionConfig = $null
    $__MtSession.AdminPortalUrl = @{}
    Clear-MtDnsCache
    Clear-MtExoCache
    Clear-MtADCache
    $__MtSession.AIAgentInfo = $null
    $__MtSession.DefenderHuntingTables = $null
    $__MtSession.IncludeAffectedObjects = $false
    $__MtSession.AffectedObjectFacts = $null
    $__MtSession.AzureCache = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
    $__MtSession.AzureDevOpsConnectionCache = $null
    # Invoke-Maester resets the per-run cache but preserves the existing GitHub session.
    # Disconnect-MtGitHub, including through Disconnect-Maester, owns clearing GitHubConnection and GitHubAuthHeader.
    # GitHubRateLimits belongs to the connection and survives per-run cache resets.
    $__MtSession.GitHubCache = @{}
    $__MtSession.SpoCache = @{}
    # FabricConnection is connection-held state and is cleared by Disconnect-Maester, not by a per-run reset.
    $__MtSession.FabricCache = @{}
    $__MtSession.TeamsCache = @{}
    # PowerPlatformConnection is connection-held state and is cleared by Disconnect-Maester, not by a per-run reset.
    $__MtSession.PowerPlatformCache = @{}
    $__MtSession.Console = $null
    $__MtSession.ConsoleOutputStream = $null
    $__MtSession.ReportAttachments = $null
    $__MtSession.CaPlanReadWarning = $null
    # $__MtSession.Connections = @() # Do not clear connections as they are used to track the connection state. This module variable should only be set by Connect-Maester and Disconnect-Maester.
}
