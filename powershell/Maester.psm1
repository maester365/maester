<#
.DISCLAIMER
	THIS CODE AND INFORMATION IS PROVIDED "AS IS" WITHOUT WARRANTY OF
	ANY KIND, EITHER EXPRESSED OR IMPLIED, INCLUDING BUT NOT LIMITED TO
	THE IMPLIED WARRANTIES OF MERCHANTABILITY AND/OR FITNESS FOR A
	PARTICULAR PURPOSE.

	Copyright (c) Microsoft Corporation. All rights reserved.
#>

## Initialize Module Configuration
#Requires -Modules Microsoft.Graph.Authentication

## Initialize Module Variables
## Update Clear-ModuleVariable function in internal/session/Clear-ModuleVariable.ps1 if you add new variables here
$__MtSession = @{
	GraphCache             = @{}
	GraphNotFoundCache     = $null               # Graph GET requests answered with 404 in this session; see Get-MtGraphNotFoundCache
	GraphBaseUri           = $null
	TestResultDetail       = @{}
	NativeTestInfo         = @{}                 # Native tests of the current run: ID -> function name and Markdown
	NativeReturnValue      = @{}                 # Native tests of the current run: ID -> what the test returned
	SettingRead            = @{}                 # Native tests of the current run: ID -> names of the settings read with Get-MtSetting
	DiscoveredFramework    = $null               # Frameworks of custom and pack suites that discovery read in the current run: key -> framework
	Connections            = @()
	ConnectionConfig       = $null             # Reference to config discovered by a connector, not an explicit run config.
	DnsCache               = @()
	DnsRecordCache         = @{}
	DnsTxtCache            = @{}                 # Raw TXT lookups shared by DNS consumers for the current run
	ExoCache               = @{}
	OrcaCache              = @{}
	ServiceTokens          = @{}                 # Set-MtServiceToken: ExchangeOnline/SecurityCompliance -> token for REST reads, memory only
	ServiceCache           = @{}                 # Invoke-MtServiceCommand: raw REST pages cached for the session
	AuthBroker             = $null               # Get-MtAuthBroker: Maester.Auth.MtTokenBroker, loaded once into its own load context
	AIAgentInfo            = $null       # Get-MtAIAgentInfo cache: @{ Agents; Error }, Error is why no agent data is available
	DefenderHuntingTables  = $null       # Test-MtDefenderAdvancedHuntingAvailable cache: $true when the Defender for Endpoint tables answer
	AzureCache             = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal) # Per-session Azure Resource Manager & Resource Graph response cache (case-sensitive for KQL queries); cleared by Clear-MtGraphCache and Clear-ModuleVariable
	AzureDevOpsConnectionCache = $null
	DataverseApiBase       = $null       # Resolved Dataverse OData API base URL (e.g. https://org123.api.crm.dynamics.com/api/data/v9.2)
	DataverseResourceUrl   = $null   # Dataverse resource URL for token acquisition (e.g. https://org123.crm.dynamics.com)
	DataverseEnvironmentId = $null # Environment identifier for display (e.g. org123.crm.dynamics.com)
	SpoCache               = @{}                 # Cache for SharePoint Online tenant settings retrieved via PnP
	FabricConnection       = $null               # Connection-held Microsoft Fabric admin API token and endpoint
	GitHubRateLimits       = $null               # Connection/host cooldowns; preserved across Invoke-Maester runs
	FabricCache            = @{}                 # Fabric admin API data cached for the current test run
	PowerPlatformConnection = $null              # Connection-held Power Platform admin API token and endpoint
	PowerPlatformCache     = @{}                 # Power Platform admin API data cached for the current test run
	GitHubCache            = @{}                 # Per-session REST response cache; cleared each Invoke-Maester run
	TeamsCache             = @{}                 # Teams admin API data cached for the current test run
	TeamsUnifiedSettingsAccessToken = $null      # Teams unified settings token acquired during Connect-Maester
	TeamsUnifiedSettingsTenantId = $null         # Tenant for the retained Teams unified settings token
	TeamsEnvironmentName   = $null                # Effective Teams PowerShell environment for the connection
	ADCache                = @{}                 # Active Directory data cache
	ADConnection           = $null               # Active Directory connection state
	ADCredential           = $null               # Active Directory credential retained only for the connected session
	ADCollectionTime       = $null               # Timestamp of last AD data collection
	IncludeAffectedObjects  = $false              # Set by Invoke-Maester: on unless -ExcludeAssets, and always with -RedactUserIdentity; gates per-test object capture
	AffectedObjectFacts    = $null               # Add-MtAffectedObjectFact: System|Type|Id -> facts about an object, merged into the AffectedObjects
	Console                = $null               # Get-MtConsoleMode result for the current Invoke-Maester run
	ConsoleOutputStream    = $null               # Output stream for Write-MtConsoleLine: 'Host', 'Output' (Azure Automation), or 'Verbose' (-PassThru)
	PackConnections        = @{}                 # Maester Packs: service -> connection state a pack connector set with Set-MtConnectionState
	ReportAttachments      = $null               # Add-MtReportAttachment: reports of other tools embedded in the HTML report
	CaPlanReadWarning      = $null               # Write-MtCaPlanReadWarning: why plan rules were left out of this run, warned once
}
New-Variable -Name __MtSession -Value $__MtSession -Scope Script -Force

# Import private and public scripts and expose the public ones
$privateScripts = @(Get-ChildItem -Path "$PSScriptRoot\internal" -Recurse -Filter "*.ps1" -ErrorAction SilentlyContinue)
$publicScripts = @(Get-ChildItem -Path "$PSScriptRoot\public" -Recurse -Filter "*.ps1" -ErrorAction SilentlyContinue)

$importErrors = @()
foreach ($script in ($privateScripts + $publicScripts)) {
	if (-not (Test-Path $script.FullName)) {
		$importErrors += "Script file not found: $($script.FullName)"
		continue
	}

	try {
		. $script.FullName
	} catch {
		$errorMessage = "Failed to import function from '$($script.FullName)': $($_.Exception.Message)"
		$importErrors += $errorMessage
		Write-Warning $errorMessage
	}
}

# Source checkout: the built-in native tests (tests/**/Test.*.ps1) are module source and are defined
# in module scope. The build concatenates them into Maester.psm1 instead.
$builtInTestRoot = Join-Path $PSScriptRoot '../tests'
if (Test-Path -LiteralPath $builtInTestRoot) {
	$builtInTestRoot = (Resolve-Path -LiteralPath $builtInTestRoot).Path
	$customTestFolder = (Join-Path $builtInTestRoot 'custom') + [System.IO.Path]::DirectorySeparatorChar
	foreach ($testFile in @(Get-ChildItem -Path $builtInTestRoot -Recurse -File -Filter 'Test.*.ps1' -ErrorAction SilentlyContinue)) {
		if ($testFile.FullName.StartsWith($customTestFolder, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
		try {
			. $testFile.FullName
		} catch {
			$importErrors += "Failed to import built-in test '$($testFile.FullName)': $($_.Exception.Message)"
			Write-Warning $importErrors[-1]
		}
	}
}

# Report import errors if any occurred
if ($importErrors.Count -gt 0) {
	Write-Warning "Module loaded with $($importErrors.Count) import error(s). Some functionality may be unavailable."
}

# Tab completion for the parameters listed in Get-MtArgumentCompleterTable. The build writes the same call.
Register-MtArgumentCompleter

# Safely import module manifest
try {
	$ModuleInfo = Import-PowerShellDataFile -Path "$PsScriptRoot/Maester.psd1" -ErrorAction Stop
} catch {
	Write-Warning "Failed to load module manifest: $($_.Exception.Message)"
	$ModuleInfo = $null
}
