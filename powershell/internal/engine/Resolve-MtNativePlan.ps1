function Resolve-MtNativePlan {
    <#
    .SYNOPSIS
    Decides, for every native test, whether it runs and if not why (design stages 5 and 6).

    .DESCRIPTION
    Gates apply in this order, and the first failing gate gives the reason (design section 6):
    invalid metadata; disabled by config; selection (IDs, excluded products, typed selectors, tags, opt-in
    service, Preview, long-running); platform; tenant type; cloud; service; licence; parameter binding.

    The default exclusions are decided by attribute, not by tag (test attribute design, section 4): a test
    with Lifecycle = 'Preview' or LongRunning is left out when the run excludes them by default
    (-AutoExcludedTag) and the test is not named by its exact ID, and a test whose service is opt-in, such
    as Active Directory, when that service is not connected.

    Each plan row has: Test, Disposition (Run, NotRun, Skipped or Error), ReasonCode, ReasonDetail,
    LegacySkipCode, Parameters (the bound hashtable), EffectiveParameters, TimeoutSeconds, Setting (the
    TestSettings row), InstancePatterns (for a family selected by instance ID) and ExactlyNamed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Test,
        [Parameter(Mandatory)] [pscustomobject] $Selection,
        [Parameter(Mandatory)] [pscustomobject] $RunConfig,
        [Parameter()] [AllowNull()] [pscustomobject] $TenantContext,
        # The include and exclude tags of the run, and which exclusions the engine added by default
        # (Preview, LongRunning, AD). The defaults are applied to native tests by attribute.
        [Parameter()] [string[]] $IncludeTag = @(),
        [Parameter()] [string[]] $ExcludeTag = @(),
        [Parameter()] [string[]] $AutoExcludedTag = @(),
        # Parameter values that win over the config (Invoke-MtTest -Parameter), by test ID.
        [Parameter()] [hashtable] $ParameterOverride = @{},
        [Parameter()] [switch] $DryRun
    )

    $environment = if ($RunConfig.PSObject.Properties['Environment']) { $RunConfig.Environment } else { $null }
    $enforce = @{ Service = $true; License = $true; TenantType = $false; Cloud = $false }
    if ($environment -and $environment.PSObject.Properties['Enforce'] -and $environment.Enforce) {
        foreach ($p in $environment.Enforce.PSObject.Properties) { if ($enforce.ContainsKey($p.Name)) { $enforce[$p.Name] = [bool]$p.Value } }
    }
    $execution = if ($RunConfig.PSObject.Properties['Execution']) { $RunConfig.Execution } else { $null }
    $registry = Get-MtServiceRegistry
    # Allow-list mode needs the rows that enable a test. Read them once, not once per test: a config copied
    # from 2.x has hundreds of rows.
    $allowListIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($Selection.DefaultAction -eq 'Skip') {
        foreach ($ts in @($RunConfig.TestSettings)) {
            if ($ts -and $ts.Id -and $ts.PSObject.Properties['Enabled'] -and $ts.Enabled -eq $true) { $null = $allowListIds.Add([string]$ts.Id) }
        }
    }

    $selectorInUse = Test-MtSelectorInUse -Selection $Selection
    # Also accept a selection supplied directly rather than through Resolve-MtSelection.
    $includeTestIds = @(Resolve-MtLegacyADSchemaSelectionId -Pattern $Selection.TestId)
    $excludeTestIds = @(Resolve-MtLegacyADSchemaSelectionId -Pattern $Selection.ExcludeTestId)
    $userExcludeTag = @($ExcludeTag | Where-Object { $_ -and $_ -notin $AutoExcludedTag })
    # How a tag pattern matches a test: by one of its own tags, else by a Maester 2.x tag, else not at all.
    $matchTag = {
        param($tags, $pattern)
        foreach ($tag in $tags.Own) { if ($tag -like $pattern) { return 'Own' } }
        foreach ($tag in $tags.Legacy) { if ($tag -like $pattern) { return 'Legacy' } }
    }
    $legacyTagUsed = [ordered]@{}

    foreach ($t in $Test) {
        $row = [ordered]@{
            Test                = $t
            Disposition         = 'Run'
            ReasonCode          = $null
            ReasonDetail        = $null
            LegacySkipCode      = $null
            Parameters          = @{}
            EffectiveParameters = @()
            TimeoutSeconds      = 0
            Setting             = $null
            InstancePatterns    = @()
            ExactlyNamed        = $false
        }
        $set = { param($disposition, $code, $detail, $legacy) $row.Disposition = $disposition; $row.ReasonCode = $code; $row.ReasonDetail = $detail; $row.LegacySkipCode = $legacy }

        # A test of a pack that did not pass the loader gate: reported, never run (Maester Packs design, section 5.5).
        if ($t.PSObject.Properties['PackStatus'] -and $t.PackStatus) {
            & $set $t.PackStatus.Disposition $t.PackStatus.ReasonCode $t.PackStatus.Reason $(if ($t.PackStatus.Disposition -eq 'NotRun') { 'Custom' })
            [pscustomobject]$row; continue
        }

        # Invalid metadata, load failures, duplicates, newer engine required.
        if ($t.Errors -and $t.Errors.Count -gt 0) {
            $first = $t.Errors[0]
            $location = if ($t.File) { " ($([System.IO.Path]::GetFileName($t.File)), line $($first.Line))" } else { '' }
            & $set 'Error' $first.Code "$($first.Message)$location"
            [pscustomobject]$row; continue
        }

        $isFamily = [bool]$t.InstanceSource
        $setting = Get-MtTestSetting -RunConfig $RunConfig -Id $t.Id
        $row.Setting = $setting

        # Config admission.
        if ($setting -and $setting.PSObject.Properties['Enabled'] -and $setting.Enabled -eq $false) {
            & $set 'NotRun' 'DisabledByConfig' $(if ($setting.PSObject.Properties['Reason'] -and $setting.Reason) { [string]$setting.Reason } else { 'Disabled in the Maester config.' })
            [pscustomobject]$row; continue
        }
        # A family is also admitted by a row for one of its instances.
        if ($Selection.DefaultAction -eq 'Skip' -and -not ($allowListIds.Contains([string]$t.Id) -or ($isFamily -and ($allowListIds | Where-Object { $_ -like "$($t.Id).*" })))) {
            & $set 'NotRun' 'NotListed' 'Selection.DefaultAction is Skip and no TestSettings row enables this test.'
            [pscustomobject]$row; continue
        }

        # Selection by ID.
        $excludedBy = @(Test-MtIdMatch -Id $t.Id -Pattern $excludeTestIds)
        if (-not $excludedBy -and $isFamily) { $excludedBy = @($excludeTestIds | Where-Object { $_.Contains('*') -and "$($t.Id).*" -like $_ }) }
        if ($excludedBy) {
            & $set 'NotRun' 'ExcludedById' "Excluded by ID ($($excludedBy -join ', '))."
            [pscustomobject]$row; continue
        }
        # -ExcludeProduct matches Product or RelatedProduct, and wins over -TestId and -Product.
        $excludedBy = @(Test-MtProductExcluded -Selection $Selection -Product (@($t.Product) + @($t.RelatedProduct)))
        if ($excludedBy) {
            & $set 'NotRun' 'ExcludedByProduct' "Excluded by product ($($excludedBy -join ', '))."
            [pscustomobject]$row; continue
        }
        if ($includeTestIds.Count -gt 0) {
            $includedBy = @(Test-MtIdMatch -Id $t.Id -Pattern $includeTestIds)
            if (-not $includedBy -and $isFamily) {
                $instancePatterns = @($includeTestIds | Where-Object { $_ -like "$($t.Id).*" -and -not ($_.Contains('*') -and "$($t.Id).*" -like $_) })
                $wholeFamily = @($includeTestIds | Where-Object { $_.Contains('*') -and "$($t.Id).*" -like $_ })
                $includedBy = @($wholeFamily) + @($instancePatterns)
                if (-not $wholeFamily) { $row.InstancePatterns = $instancePatterns }
            }
            if (-not $includedBy) {
                & $set 'NotRun' 'NotSelected' 'Not in the list of test IDs to run.'
                [pscustomobject]$row; continue
            }
            $row.ExactlyNamed = [bool]($includedBy | Where-Object { -not $_.Contains('*') })
        }

        # Typed selectors: Product (or RelatedProduct), Feature, Area, the effective severity and Suite.
        if ($selectorInUse) {
            $severity = if ($setting -and $setting.PSObject.Properties['Severity'] -and $setting.Severity) { [string]$setting.Severity } else { [string]$t.Severity }
            $miss = Test-MtSelectorMatch -Selection $Selection -Product (@($t.Product) + @($t.RelatedProduct)) -Feature $t.Feature -Area $t.Area -Severity $severity -Suite $t.Suite
            if ($miss) {
                & $set 'NotRun' 'NotSelected' "Not selected by -$($miss.Selector) ($($miss.Value -join ', '))."
                [pscustomobject]$row; continue
            }
            # A pack's suite named exactly by -Suite turns the pack on, as an exact ID does: its preview and
            # long-running tests run too (Maester Packs design, section 4.7).
            if ($t.PSObject.Properties['PackId'] -and $t.PackId -and ($Selection.Suite | Where-Object { -not $_.Contains('*') -and $_ -eq $t.Suite })) { $row.ExactlyNamed = $true }
        }

        # A pack named with -Pack (or Selection.Pack) runs whole, as an exact ID does: its preview and
        # long-running tests run too.
        if ($t.PSObject.Properties['PackSelected'] -and $t.PackSelected) { $row.ExactlyNamed = $true }

        # Selection by tag: the tags of the test and its suite and, for a built-in test, its ID and its
        # Maester 2.x tags (section 5.1). A pattern that only a 2.x tag answers is noted for the warning below.
        $tags = if ($IncludeTag.Count -gt 0 -or $userExcludeTag.Count -gt 0) { Get-MtSelectionTag -Test $t } else { $null }
        $included = $IncludeTag.Count -eq 0
        if (-not $included) {
            foreach ($pattern in $IncludeTag) {
                $via = & $matchTag $tags $pattern
                if (-not $via) { continue }
                if ($via -eq 'Legacy') { $legacyTagUsed[$pattern] = 'Include' }
                $included = $true
                break
            }
        }
        if (-not $included) {
            & $set 'NotRun' 'NotSelected' "Matched none of the tags $($IncludeTag -join ', ')."
            [pscustomobject]$row; continue
        }

        # Default exclusions, by attribute. An opt-in service that is not connected comes first.
        $optIn = @($t.Service | Where-Object { $registry.Services[$_].OptIn })
        $optInDisconnected = @($optIn | Where-Object { $TenantContext -and $TenantContext.Services.PSObject.Properties[$_] -and -not $TenantContext.Services.$_ })
        if ($optInDisconnected) {
            $first = $optInDisconnected[0]
            $name = if ($registry.Services[$first].ContainsKey('DisplayName')) { $registry.Services[$first].DisplayName } else { 'Active Directory' }
            & $set 'NotRun' 'OptInServiceNotConnected' "$name tests run only after Connect-Maester -Service $first."
            [pscustomobject]$row; continue
        }
        # A test named by its exact ID runs even if it is a preview or long-running test.
        if (-not $row.ExactlyNamed) {
            if ($t.Lifecycle -eq 'Preview' -and $AutoExcludedTag -contains 'Preview') {
                & $set 'NotRun' 'Preview' 'Preview test. Use -IncludePreview to run it.'
                [pscustomobject]$row; continue
            }
            if ($t.LongRunning -and $AutoExcludedTag -contains 'LongRunning') {
                & $set 'NotRun' 'LongRunning' 'Long-running test. Use -IncludeLongRunning to run it.'
                [pscustomobject]$row; continue
            }
        }
        # The tags the caller excludes. The tags the engine adds for Pester-format tests are not among them.
        $hits = @(foreach ($pattern in $userExcludeTag) {
                $via = & $matchTag $tags $pattern
                if (-not $via) { continue }
                if ($via -eq 'Legacy' -and -not $legacyTagUsed.Contains($pattern)) { $legacyTagUsed[$pattern] = 'Exclude' }
                $pattern
            })
        if ($hits) {
            & $set 'NotRun' 'ExcludedByTag' "Excluded by tag ($(@($hits | Select-Object -Unique) -join ', '))."
            [pscustomobject]$row; continue
        }

        # Applicability.
        $gate = Test-MtApplicability -Test $t -TenantContext $TenantContext -Enforce $enforce
        if ($gate) {
            & $set 'Skipped' $gate.ReasonCode $gate.ReasonDetail $gate.LegacySkipCode
            [pscustomobject]$row; continue
        }

        # Parameter binding.
        $values = if ($setting -and $setting.PSObject.Properties['Parameters']) { $setting.Parameters } else { $null }
        $override = if ($ParameterOverride.ContainsKey($t.Id)) { $ParameterOverride[$t.Id] } else { $null }
        $binding = ConvertTo-MtTestParameter -Test $t -ConfigValue $values -Override $override -GlobalSetting $RunConfig.GlobalSettings
        $row.EffectiveParameters = $binding.Effective
        if ($binding.Error) {
            & $set 'Error' 'InvalidConfiguration' $binding.Error
            [pscustomobject]$row; continue
        }
        $row.Parameters = $binding.Bound

        # Timeout: the test's row, then the long-running default, then the run default. 0 means none.
        $timeout = 0
        if ($execution -and $execution.PSObject.Properties['TestTimeoutSeconds'] -and $execution.TestTimeoutSeconds) { $timeout = [int]$execution.TestTimeoutSeconds }
        # A more specific value set to 0 turns off a broader timeout, so presence (not truthiness) decides.
        if ($t.LongRunning -and $execution -and $execution.PSObject.Properties['LongRunningTimeoutSeconds'] -and $null -ne $execution.LongRunningTimeoutSeconds) { $timeout = [int]$execution.LongRunningTimeoutSeconds }
        if ($setting -and $setting.PSObject.Properties['TimeoutSeconds'] -and $null -ne $setting.TimeoutSeconds) { $timeout = [int]$setting.TimeoutSeconds }
        $row.TimeoutSeconds = $timeout

        if ($DryRun) { & $set 'NotRun' 'DryRun' 'Dry run: this test would have run.' }
        [pscustomobject]$row
    }

    # One warning per run when a tag of Maester 2.x did the selecting, with the typed selector that replaces it.
    if ($legacyTagUsed.Count -gt 0) { Write-Warning (Get-MtLegacyTagWarning -Tag @($legacyTagUsed.Keys) -ExcludeTag @($legacyTagUsed.Keys | Where-Object { $legacyTagUsed[$_] -eq 'Exclude' })) }
}

function Get-MtLegacyTagWarning {
    <#
    .SYNOPSIS
    Returns the text of the warning for a run that selected tests through Maester 2.x tags.

    .DESCRIPTION
    Names each tag and, where assets/Maester.LegacyTags.json gives one, the typed selector that replaces
    it, for example -Tag CA and -Feature conditional-access (test attribute design, section 5.1). A product
    tag used in -ExcludeTag names -ExcludeProduct: -ExcludeTag EXO is now -ExcludeProduct exchange.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The -Tag and -ExcludeTag values that matched a test only through a 2.x tag.
        [Parameter(Mandatory)] [string[]] $Tag,
        # Those of the tags that matched a test only through -ExcludeTag.
        [Parameter()] [AllowEmptyCollection()] [string[]] $ExcludeTag = @()
    )

    $table = Get-MtLegacyTagTable
    $named = foreach ($t in $Tag) {
        $replacement = $null
        if ($table.Replacement.TryGetValue($t, [ref] $replacement)) {
            if ($t -in $ExcludeTag -and $replacement -like '-Product *') { $replacement = $replacement -replace '^-Product ', '-ExcludeProduct ' }
            "'$t' (now $replacement)"
        } else { "'$t'" }
    }
    if (@($named).Count -eq 1) {
        "The tag $named is a Maester 2.x tag. It still selects the same built-in tests, but tests added after Maester 3.0 do not carry it."
    } else {
        "These tags are Maester 2.x tags: $($named -join ', '). They still select the same built-in tests, but tests added after Maester 3.0 do not carry them."
    }
}

function Get-MtTestSetting {
    <#
    .SYNOPSIS
    Returns the TestSettings row for a test ID (case-insensitive), or for a family instance its parent's.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [pscustomobject] $RunConfig,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter()] [string] $ParentId
    )
    $hash = $RunConfig.TestSettingsHash
    if ($hash -and $hash.ContainsKey($Id)) { return $hash[$Id] }
    if ($ParentId -and $hash -and $hash.ContainsKey($ParentId)) { return $hash[$ParentId] }
    $null
}

function Test-MtApplicability {
    <#
    .SYNOPSIS
    Checks platform, tenant type, cloud, service and licence. Returns the first failing gate, or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [object] $Test,
        [Parameter()] [AllowNull()] [pscustomobject] $TenantContext,
        [Parameter(Mandatory)] [hashtable] $Enforce
    )

    $fail = { param($code, $detail, $legacy) [pscustomobject]@{ ReasonCode = $code; ReasonDetail = $detail; LegacySkipCode = $legacy } }
    $platform = if ($TenantContext) { $TenantContext.Platform } elseif ($IsWindows) { 'Windows' } elseif ($IsMacOS) { 'MacOS' } else { 'Linux' }
    if (@($Test.Platform).Count -gt 0 -and $platform -notin $Test.Platform) {
        return & $fail 'PlatformMismatch' "This test runs only on $($Test.Platform -join ', '); this computer runs $platform." 'NotSupported'
    }
    if (-not $TenantContext) { return $null }

    $tenantTypes = if (@($Test.TenantType).Count -gt 0) { @($Test.TenantType) } else { @('Workforce') }
    $isExternalOnlyOnWorkforce = @($Test.TenantType).Count -gt 0 -and
        'Workforce' -notin $tenantTypes -and
        $TenantContext.TenantType -eq 'Workforce'
    if (($Enforce.TenantType -or $isExternalOnlyOnWorkforce) -and -not [string]::IsNullOrWhiteSpace([string]$TenantContext.TenantType) -and $TenantContext.TenantType -ne 'Unknown' -and $TenantContext.TenantType -notin $tenantTypes) {
        return & $fail 'TenantTypeMismatch' "This test applies to $($tenantTypes -join ', ') tenants; this tenant is $($TenantContext.TenantType)." 'NotSupported'
    }
    if ($Enforce.Cloud -and @($Test.Cloud).Count -gt 0 -and $TenantContext.Cloud -ne 'Unknown' -and $TenantContext.Cloud -notin $Test.Cloud) {
        return & $fail 'CloudMismatch' "This test applies to $($Test.Cloud -join ', '); this tenant is in $($TenantContext.Cloud)." 'NotSupported'
    }

    if ($Enforce.Service) {
        if (@($Test.UnregisteredServices).Count -gt 0) {
            return & $fail 'ServiceNotRegistered' "The service $($Test.UnregisteredServices -join ', ') is not known to this version of Maester." 'NotSupported'
        }
        $registry = Get-MtServiceRegistry
        foreach ($s in @($Test.Service)) {
            $connected = $TenantContext.Services.PSObject.Properties[$s]
            if ($connected -and -not $connected.Value) {
                $entry = $registry.Services[$s]
                $legacy = $entry.LegacySkipCode
                # A pack connector's service names its own connect command.
                $text = if ($__MtSession.GraphFixture -and $__MtSession.GraphFixture.Mode -in 'Replay', 'Emulate' -and $s -ne 'Graph') {
                    "Graph replay serves Microsoft Graph only, from fixtures: $(if ($entry.DisplayName) { $entry.DisplayName } else { $s }) is not recorded, so this test does not run offline."
                } elseif ($entry.ContainsKey('Pack')) { "Not connected to $($entry.DisplayName). Run Connect-Maester -Service $s." } else { Get-MtSkippedReason -SkippedBecause $legacy }
                return & $fail 'ServiceNotConnected' $text $legacy
            }
        }
    }

    if ($Enforce.License -and @($Test.License).Count -gt 0 -and $TenantContext.Licenses.State -eq 'Known') {
        $gap = Get-MtLicenseRequirementGap -Requirement $Test.License -Licenses $TenantContext.Licenses
        if (-not ($gap | Where-Object { $_.Missing.Count -eq 0 })) {
            $skip = Get-MtLicenseSkipReason -Gap $gap
            return & $fail 'LicenseNotFound' $skip.Detail $skip.LegacySkipCode
        }
    }
    $null
}

function Test-MtLicenseRequirement {
    <#
    .SYNOPSIS
    True when the tenant has any one element of a License list; 'A&B' inside an element means all of them.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [string[]] $Requirement,
        [Parameter(Mandatory)] [object] $Licenses
    )

    [bool](Get-MtLicenseRequirementGap -Requirement $Requirement -Licenses $Licenses | Where-Object { $_.Missing.Count -eq 0 })
}

function Get-MtLicenseRequirementGap {
    <#
    .SYNOPSIS
    Returns one row per element of a License list: its tokens and the tokens the tenant does not have.
    An element is met when Missing is empty; the requirement is met when any element is.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string[]] $Requirement,
        [Parameter(Mandatory)] [object] $Licenses
    )

    $table = Get-MtLicenseTable
    $planNames = @($Licenses.ServicePlanNames)
    $planIds = @($Licenses.ServicePlanIds)
    $skuIds = @($Licenses.SkuIds)
    foreach ($element in $Requirement) {
        $tokens = @($element -split '&' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $missing = @(foreach ($token in $tokens) {
                $entry = $null
                foreach ($key in $table.Tokens.Keys) { if ($key -eq $token) { $entry = $table.Tokens[$key] } }
                $has = if ($entry) {
                    [bool](@($entry.ServicePlanIds) | Where-Object { $_ -in $planIds }) -or [bool](@($entry.SkuIds) | Where-Object { $_ -in $skuIds }) -or ($planNames -contains $token)
                } else {
                    $planNames -contains $token
                }
                if (-not $has) { $token }
            })
        [pscustomobject]@{ Element = $element; Tokens = $tokens; Missing = $missing }
    }
}

function Get-MtLicenseSkipReason {
    <#
    .SYNOPSIS
    Builds the skip message and the 2.x skip code for an unmet License, from Get-MtLicenseRequirementGap rows.
    .DESCRIPTION
    Licences are named by Microsoft's friendly name for the service plan (assets/MaesterServicePlanNames.json,
    generated from Microsoft's licensing reference). The licence table's DisplayName overrides it for Maester's
    grouping tokens, which accept more than one plan; a plan Microsoft does not list keeps its own name. One element reads "requires X and Y"; several read "requires X or Y",
    or "requires one of: X; or Y and Z" when an element joins licences.

    What the tenant lacks, kept to one short sentence:
    - it has none of the licences named: "The tenant does not have it.", "... has neither." or "... has none of them.";
    - one element, partly held: "The tenant does not have <the missing ones>.";
    - several elements, some licence held: the closest element is described, "The tenant has <held> but not
      <missing>.", since adding those is the shortest way to meet the requirement. The closest element is the one
      with the fewest licences missing, then the most held, then the first.
    The 2.x code is that of the first missing token of the closest element that has one, else 'Custom'.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [object[]] $Gap
    )

    $table = Get-MtLicenseTable
    $planNames = Get-MtServicePlanName
    $entryOf = { param($token) foreach ($key in $table.Tokens.Keys) { if ($key -eq $token) { return $table.Tokens[$key] } } }
    # The table's DisplayName overrides Microsoft's name for Maester's grouping tokens; every other token is a
    # service plan and takes Microsoft's friendly name; a plan Microsoft does not list keeps its own name.
    $namesOf = {
        param([string[]] $Tokens)
        foreach ($token in $Tokens) {
            $entry = & $entryOf $token
            if ($entry -and $entry.DisplayName) { $entry.DisplayName }
            elseif ($planNames.ContainsKey($token)) { $planNames[$token] }
            else { $token }
        }
    }
    $join = {
        param([string[]] $Names, [string] $Word)
        if ($Names.Count -eq 1) { $Names[0] }
        elseif ($Names.Count -eq 2) { "$($Names[0]) $Word $($Names[1])" }
        else { ($Names[0..($Names.Count - 2)] -join ', ') + ", $Word $($Names[-1])" }
    }

    $elements = [System.Collections.Generic.List[string[]]]::new()
    foreach ($row in $Gap) { $elements.Add([string[]]@(& $namesOf $row.Tokens)) }
    $joined = $false
    foreach ($names in $elements) { if ($names.Count -gt 1) { $joined = $true } }
    $required = if ($elements.Count -eq 1) {
        & $join $elements[0] 'and'
    } elseif (-not $joined) {
        & $join @(foreach ($names in $elements) { $names[0] }) 'or'
    } else {
        'one of: ' + (@(foreach ($names in $elements) { & $join $names 'and' }) -join '; or ')
    }

    $allTokens = [System.Collections.Generic.HashSet[string]]::new()
    $allMissing = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($row in $Gap) {
        foreach ($token in $row.Tokens) { $null = $allTokens.Add($token) }
        foreach ($token in $row.Missing) { $null = $allMissing.Add($token) }
    }
    $closest = $Gap | Sort-Object -Stable -Property { $_.Missing.Count }, { $_.Missing.Count - $_.Tokens.Count } | Select-Object -First 1
    $missing = & $join @(& $namesOf $closest.Missing) 'and'
    $held = @($closest.Tokens | Where-Object { $_ -notin $closest.Missing })
    $lacks = if ($allMissing.Count -eq $allTokens.Count) {
        if ($allTokens.Count -eq 1) { 'The tenant does not have it.' } elseif ($allTokens.Count -eq 2) { 'The tenant has neither.' } else { 'The tenant has none of them.' }
    } elseif ($Gap.Count -gt 1 -and $held.Count -gt 0) {
        "The tenant has $(& $join @(& $namesOf $held) 'and') but not $missing."
    } else {
        "The tenant does not have $missing."
    }

    $legacy = 'Custom'
    foreach ($token in $closest.Missing) {
        $entry = & $entryOf $token
        if ($entry -and $entry.LegacySkipCode) { $legacy = $entry.LegacySkipCode; break }
    }
    [pscustomobject]@{ Detail = "This test requires $required. $lacks"; LegacySkipCode = $legacy }
}

function Get-MtServicePlanName {
    <#
    .SYNOPSIS
    Returns Microsoft's friendly name for each service plan name (assets/MaesterServicePlanNames.json), as a
    hashtable, whose keys are case-insensitive. Cached for the session.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    if (-not $script:__MtServicePlanNames) {
        $names = @{}
        $path = Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/MaesterServicePlanNames.json'
        $data = Get-Content -Path $path -Raw | ConvertFrom-Json
        foreach ($plan in $data.plans.PSObject.Properties) { $names[$plan.Name] = [string]$plan.Value }
        $script:__MtServicePlanNames = $names
    }
    $script:__MtServicePlanNames
}

function Get-MtLicenseTable {
    <#
    .SYNOPSIS
    Returns the licence token table (assets/MaesterLicenseTable.psd1). Cached for the session.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    if (-not $script:__MtLicenseTable) {
        $script:__MtLicenseTable = Import-PowerShellDataFile -Path (Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/MaesterLicenseTable.psd1')
    }
    $script:__MtLicenseTable
}

function ConvertTo-MtTestParameter {
    <#
    .SYNOPSIS
    Validates parameter values from the config against a test's param() block (design appendix A.5).

    .DESCRIPTION
    Returns Bound (a hashtable to splat), Effective (name, value, source, kind and setting of every
    parameter) and Error (a message, or $null). PowerShell's own binder is too lenient for this: it turns
    90.5 into 90 and accepts abbreviated names, so the engine checks names and types itself.

    The most specific value wins: the run's -Parameter value, then the test's TestSettings row, then the
    GlobalSettings entry a parameter names with [MaesterParameter(Setting = ...)], then the default.

    A value may use an [Alias] of the parameter, such as its name before it was renamed. One source
    that gives both names is an error, as it is when PowerShell binds them.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [object] $Test,
        [Parameter()] [AllowNull()] [object] $ConfigValue,
        [Parameter()] [AllowNull()] [object] $Override,
        [Parameter()] [AllowNull()] [object] $GlobalSetting
    )

    $bound = @{}
    $sources = @{}
    $names = @{}
    $errors = [System.Collections.Generic.List[string]]::new()
    $common = [System.Management.Automation.PSCmdlet]::CommonParameters + [System.Management.Automation.PSCmdlet]::OptionalCommonParameters
    $kinds = Get-MtParameterKindRegistry

    $inputs = [System.Collections.Generic.List[object]]::new()
    foreach ($pair in @(@{ Source = 'Config'; Values = $ConfigValue }, @{ Source = 'Parameter'; Values = $Override })) {
        if ($null -eq $pair.Values) { continue }
        $properties = if ($pair.Values -is [System.Collections.IDictionary]) {
            foreach ($k in $pair.Values.Keys) { [pscustomobject]@{ Name = [string]$k; Value = $pair.Values[$k] } }
        } else { $pair.Values.PSObject.Properties | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Value = $_.Value } } }
        foreach ($p in $properties) { $inputs.Add([pscustomobject]@{ Name = $p.Name; Value = $p.Value; Source = $pair.Source }) }
    }

    foreach ($item in $inputs) {
        $parameter = $Test.Parameters | Where-Object { $_.Name -eq $item.Name } | Select-Object -First 1
        if (-not $parameter) { $parameter = $Test.Parameters | Where-Object { $item.Name -in $_.Aliases } | Select-Object -First 1 }
        if ($item.Name -in $common) { $errors.Add("'$($item.Name)' is a common parameter and cannot be set."); continue }
        if (-not $parameter) { $errors.Add("The test has no parameter '$($item.Name)'."); continue }
        if ($parameter.EngineOwned) { $errors.Add("'$($item.Name)' is supplied by the engine and cannot be set."); continue }
        $key = "$($item.Source)|$($parameter.Name)"
        if ($names.ContainsKey($key)) { $errors.Add("'$($names[$key])' and '$($item.Name)' are two names of the same parameter. Set only '$($parameter.Name)'."); continue }
        $names[$key] = $item.Name
        $converted = ConvertTo-MtParameterValue -Parameter $parameter -Value $item.Value -Kinds $kinds
        if ($converted.Error) { $errors.Add("Parameter '$($parameter.Name)': $($converted.Error)"); continue }
        $bound[$parameter.Name] = $converted.Value
        $sources[$parameter.Name] = $item.Source
    }

    # A parameter that neither the test's row nor the run sets takes its setting from GlobalSettings.
    foreach ($parameter in @($Test.Parameters | Where-Object { $_.PSObject.Properties['Setting'] -and $_.Setting -and -not $_.EngineOwned })) {
        if ($bound.ContainsKey($parameter.Name) -or $null -eq $GlobalSetting) { continue }
        $hasSetting = if ($GlobalSetting -is [System.Collections.IDictionary]) { $GlobalSetting.Contains($parameter.Setting) } else { $null -ne $GlobalSetting.PSObject.Properties[$parameter.Setting] }
        if (-not $hasSetting) { continue }
        $value = if ($GlobalSetting -is [System.Collections.IDictionary]) { $GlobalSetting[$parameter.Setting] } else { $GlobalSetting.($parameter.Setting) }
        if ($null -eq $value) { continue }
        # A blank string leaves the setting unset (Test-MtGlobalSetting), so a parameter with a kind keeps its default.
        if ($parameter.Kind -and $parameter.Type -eq 'string' -and $value -is [string] -and [string]::IsNullOrWhiteSpace($value)) { continue }
        $converted = ConvertTo-MtParameterValue -Parameter $parameter -Value $value -Kinds $kinds
        if ($converted.Error) { $errors.Add("Setting '$($parameter.Setting)' (parameter '$($parameter.Name)'): $($converted.Error)"); continue }
        $bound[$parameter.Name] = $converted.Value
        $sources[$parameter.Name] = 'Setting'
    }

    # Effective is what the results record. The value of a parameter bound to a sensitive setting is
    # redacted there, wherever it came from; the test still receives the real value in Bound.
    $settingRegistry = (Get-MtSettingRegistry).Settings
    $effective = foreach ($parameter in @($Test.Parameters | Where-Object { -not $_.EngineOwned })) {
        $hasValue = $bound.ContainsKey($parameter.Name)
        $settingName = if ($parameter.PSObject.Properties['Setting']) { $parameter.Setting } else { $null }
        $sensitive = $hasValue -and $settingName -and $settingRegistry.ContainsKey($settingName) -and $settingRegistry[$settingName].Sensitive
        [pscustomobject]@{
            Name    = $parameter.Name
            Value   = if ($sensitive) { '[redacted]' } elseif ($hasValue) { $bound[$parameter.Name] } else { $parameter.Default }
            Source  = if ($hasValue) { $sources[$parameter.Name] } else { 'Default' }
            Kind    = $parameter.Kind
            Setting = $settingName
        }
    }

    [pscustomobject]@{
        Bound     = $bound
        Effective = @($effective)
        Error     = if ($errors.Count -gt 0) { $errors -join ' ' } else { $null }
    }
}

function ConvertTo-MtParameterValue {
    <#
    .SYNOPSIS
    Converts one config value to a parameter's type, or returns an error (design appendix A.5).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [object] $Parameter,
        [Parameter()] [AllowNull()] [object] $Value,
        [Parameter(Mandatory)] [hashtable] $Kinds
    )

    $result = { param($v, $e) [pscustomobject]@{ Value = $v; Error = $e } }
    # A UI may store { "Id": "...", "DisplayName": "..." }; the test always receives the ID.
    $unwrap = {
        param($v)
        if ($v -is [System.Collections.IDictionary] -and $v.Contains('Id')) { return $v['Id'] }
        if ($v -is [pscustomobject] -and $v.PSObject.Properties['Id']) { return $v.Id }
        if ($v -is [datetime]) { return $v.ToString('o', [System.Globalization.CultureInfo]::InvariantCulture) }
        $v
    }

    switch ($Parameter.Type) {
        'int' {
            if ($Value -is [bool] -or $Value -is [string] -or $null -eq $Value) { return & $result $null 'expected a whole number.' }
            if ($Value -is [double] -or $Value -is [decimal] -or $Value -is [single]) {
                if ([math]::Truncate([double]$Value) -ne [double]$Value) { return & $result $null 'expected a whole number, not a fraction.' }
            }
            try { $number = [long]$Value } catch { return & $result $null 'expected a whole number.' }
            if ($number -lt [int]::MinValue -or $number -gt [int]::MaxValue) { return & $result $null 'the number is out of range.' }
            $converted = [int]$number
        }
        { $_ -in 'bool', 'switch' } {
            if ($Value -isnot [bool]) { return & $result $null 'expected true or false.' }
            $converted = if ($Parameter.Type -eq 'switch') { [switch]$Value } else { [bool]$Value }
        }
        'string' {
            $Value = & $unwrap $Value
            if ($Value -isnot [string]) { return & $result $null 'expected a string.' }
            $converted = $Value
        }
        'string[]' {
            $items = @(foreach ($v in @($Value)) { & $unwrap $v })
            if ($items | Where-Object { $_ -isnot [string] }) { return & $result $null 'expected a string or a list of strings.' }
            $converted = [string[]]$items
        }
        'object[]' {
            # A list of objects, such as EmergencyAccessAccounts: { "Id": "...", "Type": "group" }.
            $items = @(@($Value) | Where-Object { $null -ne $_ })
            if ($items | Where-Object { $_ -isnot [System.Collections.IDictionary] -and $_ -isnot [System.Management.Automation.PSCustomObject] }) { return & $result $null 'expected a list of objects.' }
            return & $result ([object[]]@(foreach ($item in $items) { if ($item -is [System.Collections.IDictionary]) { [pscustomobject]$item } else { $item } })) $null
        }
        default { return & $result $null "type '$($Parameter.Type)' cannot be set from the config." }
    }

    foreach ($v in @($converted)) {
        if ($Parameter.Range -and ($v -lt $Parameter.Range[0] -or $v -gt $Parameter.Range[1])) {
            return & $result $null "$v is outside the allowed range $($Parameter.Range[0]) to $($Parameter.Range[1])."
        }
        if ($Parameter.AllowedValues -and -not ($Parameter.AllowedValues | Where-Object { $_ -eq $v })) {
            return & $result $null "'$v' is not one of $($Parameter.AllowedValues -join ', ')."
        }
        if ($Parameter.Kind -and $Kinds.Kinds.ContainsKey($Parameter.Kind)) {
            $pattern = $Kinds.Kinds[$Parameter.Kind].Pattern
            if ($pattern -and $v -notmatch $pattern) { return & $result $null "'$v' is not a valid $($Parameter.Kind)." }
        }
    }
    & $result $converted $null
}
