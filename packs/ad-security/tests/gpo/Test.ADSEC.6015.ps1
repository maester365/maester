function Test-MtAdsecGpoDeployedFile {
    <#
    .SYNOPSIS
    Lists files copied by Group Policy Preferences and software installed by Group Policy whose source can be changed by principals outside Tier 0, sits on a server outside the forest, or names a server that does not resolve.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6015',
        Title        = 'Files and software deployed by Group Policy should come from places only Tier 0 principals can change',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1072', 'T1484.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:groupPolicyContainer:ReadProperty', 'ActiveDirectory:File:SYSVOL:Read', 'ActiveDirectory:Ldap:packageRegistration:ReadProperty'),
        Tag          = ('ADSEC', 'GroupPolicy', 'SYSVOL')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads SYSVOL over SMB, which needs Windows.'
        return $null
    }
    $policies = @(Get-AdsecSysvolPolicy)
    if ($policies.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No Group Policy objects could be read from the domain, so this could not be checked.') }
    $critical = Get-AdsecCriticalGpoLink
    $unreadable = [System.Collections.Generic.List[object]]::new()
    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $pathCache = @{}
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $sources = 0
    $rows = foreach ($policy in $policies) {
        $deployed = [System.Collections.Generic.List[object]]::new()
        # Software installation packages live in the directory, below the GPO's object.
        $packages = try {
            @(Invoke-AdsecLdapSearch -BaseDN $policy.DistinguishedName -Filter '(objectClass=packageRegistration)' -Attributes 'displayName', 'msiFileList')
        } catch { $unchecked.Add("$($policy.DisplayName) software installation packages ($($_.Exception.Message))"); @() }
        foreach ($package in $packages) {
            $scope = if ($package.DistinguishedName -match ',CN=User,') { 'User' } else { 'Computer' }
            foreach ($file in @($package.msiFileList)) {
                # Each value is "<index>:<path>"; index 0 is the package, others are transforms.
                $path = ([string]$file -replace '^\d+:', '').Trim()
                if ($path) { $deployed.Add([pscustomobject]@{ Kind = "Software installation ($scope)"; Name = [string]$package.displayName; Path = $path }) }
            }
        }
        if ($policy.Readable) {
            try {
                foreach ($item in @(Get-AdsecGpoPreferenceItem -Policy $policy -File 'Files\Files.xml' -Element 'File')) {
                    $properties = $item.Properties
                    if ($null -eq $properties) { continue }
                    $from = $properties.GetAttribute('fromPath')
                    if ($from) { $deployed.Add([pscustomobject]@{ Kind = "File copy ($($item.Scope))"; Name = $properties.GetAttribute('targetPath'); Path = $from }) }
                }
            } catch {
                Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "Files.xml: $($_.Exception.Message)"
            }
        } else {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy
        }
        foreach ($source in $deployed) {
            $sources++
            # Only sources on a share can be checked from here; a local path is on each computer.
            foreach ($path in @($source.Path | Where-Object { $_ -match '^\\\\[^\\]+\\' })) {
                if (-not $pathCache.ContainsKey($path)) { $pathCache[$path] = Get-AdsecPathWriter -Path $path -Privileged $privileged }
                $check = $pathCache[$path]
                if ($null -eq $forestDomains) { $forestDomains = @(Get-AdsecForestDnsName) }
                $foreign = Get-AdsecForeignHost -Path $path -ForestDomain $forestDomains
                if ($check.Status -eq 'Unreachable' -and -not $foreign) { $unchecked.Add("$path ($($check.Error))"); continue }
                $found = @(
                    if ($foreign) { [pscustomobject]@{ Sid = $null; Principal = "Administrators of $foreign"; Problem = 'The server is outside this forest' } }
                    if ($check.Status -eq 'HostNotFound') {
                        [pscustomobject]@{ Sid = $null; Principal = 'Anyone who can register the name'; Problem = 'The server name does not resolve' }
                    } elseif ($check.Status -eq 'Read') {
                        foreach ($writer in $check.Writers) { [pscustomobject]@{ Sid = $writer.Sid; Principal = (Get-AdsecPrincipalLabel -Sid $writer.Sid); Problem = "Can change it: $($writer.Rights -join ', ')" } }
                    }
                )
                foreach ($item in $found) {
                    [pscustomobject]@{
                        _Ids        = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName, $path) + @(if ($item.Sid) { $item.Sid; Resolve-AdsecSid -Sid $item.Sid })
                        GPO         = $policy.DisplayName
                        'Linked to' = $critical[$policy.Guid.ToLowerInvariant()]
                        Deploys     = "$($source.Kind): $($source.Name)"
                        Source      = $path
                        Principal   = $item.Principal
                        Problem     = $item.Problem
                    }
                }
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6015' -Rows $rows -Unreadable $unreadable -Unchecked $unchecked `
        -NothingFound 'No deployed file or package that could be checked can be changed outside Tier 0' `
        -PassSummary "Well done. None of the $sources file(s) and package(s) deployed by Group Policy can be changed by principals outside Tier 0." `
        -FailSummary '{0} problem(s) found with files and software deployed by Group Policy: whoever controls the source decides what is installed or copied to every computer the GPO applies to.')
}
