function Test-MtPurviewAiSensitivityLabelsForFiles {
    <#
    .SYNOPSIS
    Check whether a Microsoft Purview policy publishes a file-scoped label to users or groups.

    .DESCRIPTION
    Checks for an enforced policy that publishes a sensitivity label for files used by Microsoft 365 Copilot.
    A targeted publication is sufficient. The report describes the configured audience without testing
    policy delivery or label inheritance in Copilot.

    .EXAMPLE
    Test-MtPurviewAiSensitivityLabelsForFiles

    Returns true if a sensitivity label scoped to files is published in the tenant.

    .LINK
    https://maester.dev/docs/commands/Test-MtPurviewAiSensitivityLabelsForFiles
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Files is the Microsoft Purview sensitivity label scope being tested')]
    [MaesterTest(
        Id = 'MT.1173',
        Title = 'Sensitivity labels are published for files used by Microsoft 365 Copilot.',
        Product = 'purview',
        Feature = 'information-protection',
        Area = 'data-protection',
        ResourceType = 'Tenant',
        Severity = 'Low',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'None',
        Control = 'nist-800-53-r5:AC-16',
        Service = 'SecurityCompliance',
        Author = 'OfirGavish'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Test-MtPurviewAiSensitivityLabelsForFiles: Checking for sensitivity labels published with the File scope."

    try {
        $labels = Get-Label -ErrorAction Stop
        # The service returns a 'Force Validate not set' notice for each policy. It doesn't affect the properties read here.
        $labelPolicies = Get-LabelPolicy -ErrorAction Stop -WarningAction SilentlyContinue

        # A label policy is "published" when it is in Enforce mode AND, when the Enabled property is exposed by
        # the SCC schema, it is also enabled. Some tenant/SCC versions omit Enabled entirely on label policies,
        # in which case Enforce mode alone is the published signal.
        $publishedPolicies = @($labelPolicies | Where-Object {
                $_.Mode -eq 'Enforce' -and
                (($_.PSObject.Properties.Match('Enabled').Count -eq 0) -or $_.Enabled)
            })
        # ContentType is a multi-valued field including 'File', 'Email', 'Site', 'UnifiedGroup', 'PurviewAssets' etc.
        $fileLabels = @($labels | Where-Object { $_.ContentType -match 'File' })

        # Resolve technical names across the whole inventory before checking File scope.
        # A label for another workload can share a file label's display name.
        $byId = @{}
        $byName = @{}
        $fileIds = @{}
        foreach ($label in $labels) {
            $ids = @($label.Guid, $label.ImmutableId | ForEach-Object { $_ -as [guid] } |
                    Where-Object { $_ -and $_ -ne [guid]::Empty } | Select-Object -Unique)
            $id = $ids[0]
            foreach ($aliasId in $ids) {
                if (!$byId.ContainsKey($aliasId)) { $byId[$aliasId] = $id }
                elseif ($byId[$aliasId] -ne $id) { $byId[$aliasId] = $null }
            }
            if ($label.Name) {
                if (!$byName.ContainsKey($label.Name)) { $byName[$label.Name] = $id }
                elseif ($byName[$label.Name] -ne $id) { $byName[$label.Name] = $null }
            }
            if ($id -and $label.ContentType -match 'File') { $fileIds[$id] = $true }
        }

        $publishedFileLabels = @{}
        $audiences = @()
        $unknown = $false
        foreach ($policy in $publishedPolicies) {
            # Prefer the IDs supplied by this policy. Older responses can expose only Labels.
            $references = if ($policy.ScopedLabels) { $policy.ScopedLabels } else { $policy.Labels }
            $policyFileIds = foreach ($reference in $references) {
                $guid = $reference -as [guid]
                $id = if ($guid) { $byId[$guid] } elseif (!$policy.ScopedLabels) { $byName[[string]$reference] }
                if (!$id) { $unknown = $true }
                elseif ($fileIds[$id]) { $id }
            }
            if (!$policyFileIds) { continue }

            # Keep the audience with its own policy. A different policy may publish only email labels.
            $targets = @($policy.ExchangeLocation | ForEach-Object {
                    if ($_ -is [string]) { $_ }
                    else { $_.ImmutableIdentity ?? $_.Identity ?? $_.Name }
                } | Where-Object { $_ })
            if (!$targets.Count -and !$policy.ModernGroupLocation) {
                if ($policy.ExchangeLocation -or $null -eq $policy.ExchangeLocation -or $null -eq $policy.ModernGroupLocation) {
                    $unknown = $true
                }
                continue
            }
            $audience = if ($policy.ExchangeLocationException -or $policy.ModernGroupLocationException -or $policy.PolicyRBACScopes) {
                'Restricted'
            } elseif ($targets -notcontains 'All') {
                'Selected users or groups'
            } elseif ($null -eq $policy.ExchangeLocationException -or $null -eq $policy.ModernGroupLocationException -or $null -eq $policy.PolicyRBACScopes) {
                'Restrictions not verified'
            } else {
                'All users'
            }
            $audiences += $audience
            foreach ($id in $policyFileIds) { $publishedFileLabels[$id] = $true }
        }

        $hasPublishedPolicy = $publishedPolicies.Count -ge 1
        $hasFileLabel = $fileLabels.Count -ge 1
        $hasPublishedFileLabel = $publishedFileLabels.Count -ge 1
        $investigate = $unknown -and $hasFileLabel -and !$hasPublishedFileLabel
        $portalLink = "https://purview.microsoft.com/informationprotection/labels"
        $testResultMarkdown = if ($hasPublishedFileLabel) {
            "Well done. At least one [sensitivity label]($portalLink) is published for files."
        } elseif ($investigate) {
            "Check the [sensitivity label policies]($portalLink). The file label or its publishing audience could not be verified."
        } else {
            "No policy publishes a file-scoped [sensitivity label]($portalLink) to users or groups."
        }
        if ($unknown -and $hasPublishedFileLabel) {
            $testResultMarkdown += " Some other label references or audiences could not be verified."
        }

        $passResult = "✅ Pass"
        $failResult = "❌ Fail"
        $status = if ($hasPublishedFileLabel) { $passResult } elseif ($investigate) { 'Investigate' } else { $failResult }
        $details = if ($investigate) { 'Unknown' } else { "$($publishedFileLabels.Count) published file-scoped label(s)" }
        if ($audiences) { $details += " · $(($audiences | Sort-Object -Unique) -join ', ')" }
        $result = "| Check | Status | Details |`n"
        $result += "| --- | --- | --- |`n"
        $result += "| Published label policy exists | $(if ($hasPublishedPolicy) { $passResult } else { $failResult }) | $($publishedPolicies.Count) policy(ies) published |`n"
        $result += "| Label with File scope exists | $(if ($hasFileLabel) { $passResult } else { $failResult }) | $($fileLabels.Count) label(s) scoped to files |`n"
        $result += "| File-scoped label is published | $status | $details |`n"

        Add-MtTestResultDetail -Result "$testResultMarkdown`n`n$result" -Investigate:$investigate
        if ($investigate) { return $null }
        return $hasPublishedFileLabel
    } catch {
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode -in @(401, 403)) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }
}
