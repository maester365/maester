<#
.SYNOPSIS
Writes a Maester Backup store with two weeks of daily backups of a made-up tenant, for tests and screenshots of the
tools that read a store (Get-MtBackup, Compare-MtBackup, the console browser, Maester Desktop) when no tenant can be read.

.DESCRIPTION
The store is written with Maester core's own engine ([Maester.Engine.Backup.MtBackupStore] from Maester.Engine.dll),
so its files are exactly what Backup-MtTenant writes: canonical object envelopes named by SHA-256, and one manifest per
backup. Objects change from day to day the way a real tenant's do (a Conditional Access policy turned to report-only, a
user excluded, a named location removed, a compliance setting relaxed), and some types are gaps in every backup
(forbidden, not licensed), so every backup is partial. Nothing reaches a tenant.

The output is deterministic: the dates, IDs and objects are fixed, and each type's API version, path and volatile
properties are pinned in this script rather than read from the catalogue, so the same script gives the same snapshot
IDs, object SHA-256 values and content hashes on every machine and with every catalogue. The catalogue is read only to
list its other types as skipped, as a real run does. expected.json beside this script holds what the store contains and
what changes between consecutive days; tools that read a store test against it.

.EXAMPLE
./powershell/tests/fixtures/backup/New-BackupFixtureStore.ps1 -Path ./TestResults/backup-fixture

Writes the 14 backups into ./TestResults/backup-fixture with the engine and catalogue of this repository.

.EXAMPLE
./New-BackupFixtureStore.ps1 -Path ../.data/backup-fixture -ModulePath ../../bundle/output/bundle/modules/Maester/3.1.0

Writes the store with the engine of a built Maester module.
#>
[CmdletBinding()]
param(
    # The store folder; created when missing. Snapshots that are already there are left alone.
    [Parameter(Mandatory)] [string] $Path,
    # A Maester module folder (holds lib/Maester.Engine.dll and assets/backup/catalogue). Default: this repository's.
    [string] $ModulePath = (Join-Path $PSScriptRoot '../../..'),
    [string] $TenantId = 'c0a7e1f2-5b6d-4e8a-9f10-2b3c4d5e6f70',
    [ValidateRange(1, 28)] [int] $Days = 14,
    # The day of the last backup, UTC. Keep the default so expected.json applies.
    [datetime] $LastDay = '2026-12-14'
)

$ErrorActionPreference = 'Stop'
$invariant = [System.Globalization.CultureInfo]::InvariantCulture
# A [datetime] parameter has no kind; the engine would read it as local time and the snapshot IDs would move with the time zone.
$LastDay = [datetime]::SpecifyKind($LastDay.Date, [System.DateTimeKind]::Utc)

if (-not ('Maester.Engine.Backup.MtBackupStore' -as [type])) {
    Add-Type -Path (Join-Path $ModulePath 'lib/Maester.Engine.dll')
}

# The types this tenant has, as the catalogue described them when the fixture was written. Pinned here so a catalogue
# change (a new volatile property, a move to v1.0) does not change the fixture's hashes.
$common = @('createdDateTime', 'lastModifiedDateTime', 'modifiedDateTime')
$typeInfo = [ordered]@{
    'copilot/limited-mode'                                    = @('beta', '/copilot/admin/settings/limitedMode', $common)
    'entra/authentication-method-policy'                      = @('beta', '/policies/authenticationMethodsPolicy', $common)
    'entra/authorization-policy'                              = @('beta', '/policies/authorizationPolicy', $common)
    'entra/conditional-access-policy'                         = @('beta', '/identity/conditionalAccess/policies', $common)
    'entra/cross-tenant-access-policy-configuration-default'  = @('beta', '/policies/crossTenantAccessPolicy/default', $common)
    'entra/group-lifecycle-policy'                            = @('v1.0', '/groupLifecyclePolicies', $common)
    'entra/named-location-policy'                             = @('beta', '/identity/conditionalAccess/namedLocations', $common)
    'entra/role-definition'                                   = @('v1.0', '/roleManagement/directory/roleDefinitions', $common)
    'entra/security-defaults'                                 = @('beta', '/policies/identitySecurityDefaultsEnforcementPolicy', $common)
    'global-secure-access/forwarding-profile'                 = @('beta', '/networkAccess/forwardingProfiles', $common)
    'graph/forms-settings'                                    = @('beta', '/admin/forms/settings', $common)
    'intune/app-protection-policy-android'                    = @('beta', '/deviceAppManagement/androidManagedAppProtections', $common)
    'intune/app-protection-policy-ios'                        = @('beta', '/deviceAppManagement/iosManagedAppProtections', $common)
    'intune/configuration-policy'                             = @('beta', '/deviceManagement/configurationPolicies', ($common + 'settingCount', 'isAssigned'))
    'intune/device-and-app-management-assignment-filter'      = @('beta', '/deviceManagement/assignmentFilters', $common)
    'intune/device-compliance-policy'                         = @('beta', '/deviceManagement/deviceCompliancePolicies', ($common + 'version'))
    'intune/device-management-settings'                       = @('beta', '/deviceManagement/settings', $common)
    'intune/role-scope-tag'                                   = @('beta', '/deviceManagement/roleScopeTags', $common)
    'intune/windows-autopilot-deployment-profile'             = @('beta', '/deviceManagement/windowsAutopilotDeploymentProfiles', $common)
    'sharepoint/sharepoint-settings'                          = @('beta', '/admin/sharepoint/settings', $common)
}

# Types that are gaps in every backup, as a tenant shows them.
$gaps = @{
    'entra/role-eligibility-schedule'             = @{ status = 'forbidden'; detail = '403 Forbidden: Missing scope permissions on the request. API requires one of RoleEligibilitySchedule.Read.Directory.' }
    'entra/role-assignment-schedule'              = @{ status = 'forbidden'; detail = '403 Forbidden: Missing scope permissions on the request. API requires one of RoleAssignmentSchedule.Read.Directory.' }
    'intune/cloud-provisioning-policy-windows365' = @{ status = 'notLicensed'; detail = '403 accessDenied: the tenant has no Windows 365 licence. If it has one, check the CloudPC.Read.All permission.' }
    'intune/azure-network-connection-windows365'  = @{ status = 'notLicensed'; detail = '403 accessDenied: the tenant has no Windows 365 licence. If it has one, check the CloudPC.Read.All permission.' }
    'global-secure-access/filtering-policy'       = @{ status = 'notLicensed'; detail = 'Request not applicable to target tenant.' }
    'defender/custom-detection-rule'              = @{ status = 'forbidden'; detail = '403 Forbidden: CustomDetection.Read.All is not granted.' }
}

# Every other catalogue type is listed as skipped, as a real run that did not select it lists it.
$catalogueTypes = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($name in $typeInfo.Keys) { $null = $catalogueTypes.Add($name) }
foreach ($name in $gaps.Keys) { $null = $catalogueTypes.Add($name) }
$catalogueRoot = Join-Path $ModulePath 'assets/backup/catalogue'
if (Test-Path -LiteralPath $catalogueRoot) {
    foreach ($file in Get-ChildItem -LiteralPath $catalogueRoot -Filter *.json -Recurse) {
        $entry = Get-Content -Raw -LiteralPath $file.FullName | ConvertFrom-Json -AsHashtable
        if ($entry.type) { $null = $catalogueTypes.Add($entry.type) }
    }
}

$store = [Maester.Engine.Backup.MtBackupStore]::Open((New-Item -ItemType Directory -Force -Path $Path).FullName)

function Get-FixtureId([int] $n) { 'c0a7e1f2-0000-4000-8000-{0:x12}' -f $n }
$users = @{ breakGlass1 = Get-FixtureId 9001; breakGlass2 = Get-FixtureId 9002; contractor = Get-FixtureId 9003; helpdesk = Get-FixtureId 9004 }
$groups = @{ allStaff = Get-FixtureId 8001; pilot = Get-FixtureId 8002; devices = Get-FixtureId 8003; admins = Get-FixtureId 8004 }

# The tenant on one day (0 is the first backup): type -> list of @{ key; name; object }. Later days change it.
function Get-FixtureTenant([int] $day) {
    $t = [ordered]@{}
    $ca = { param($n, $name, $state, $grant, $extra)
        $policy = [ordered]@{
            id = Get-FixtureId $n; displayName = $name; state = $state
            createdDateTime = '2026-03-01T09:00:00Z'; modifiedDateTime = "2026-12-$('{0:d2}' -f (1 + $day))T08:00:00Z"
            conditions = [ordered]@{
                clientAppTypes = @('all')
                applications = [ordered]@{ includeApplications = @('All'); excludeApplications = @() }
                users = [ordered]@{ includeUsers = @('All'); excludeUsers = @($users.breakGlass1, $users.breakGlass2); includeGroups = @(); excludeGroups = @(); includeRoles = @() }
                locations = $null; platforms = $null; signInRiskLevels = @(); userRiskLevels = @()
            }
            grantControls = [ordered]@{ operator = 'OR'; builtInControls = @($grant); authenticationStrength = $null }
            sessionControls = $null
        }
        if ($extra) { & $extra $policy }
        @{ key = $policy.id; name = $name; object = $policy }
    }
    $t['entra/conditional-access-policy'] = [System.Collections.Generic.List[object]]@(
        (& $ca 101 'Require MFA for all users' 'enabled' 'mfa' {
            param($p)
            # Day 9: a contractor is excluded "for a week".
            if ($day -ge 9) { $p.conditions.users.excludeUsers += $users.contractor }
        }),
        (& $ca 102 'Block legacy authentication' 'enabled' 'block' { param($p) $p.conditions.clientAppTypes = @('exchangeActiveSync', 'other') }),
        (& $ca 103 'Require compliant device for admins' $(if ($day -ge 4) { 'enabled' } else { 'enabledForReportingButNotEnforced' }) 'compliantDevice' {
            param($p) $p.conditions.users.includeUsers = @(); $p.conditions.users.includeRoles = @('62e90394-69f5-4237-9190-012177145e10', 'e8611ab8-c189-46e8-94e1-60213ab1f814')
        }),
        (& $ca 104 'Block sign-in from risky countries' 'enabled' 'block' {
            param($p) $p.conditions.locations = [ordered]@{ includeLocations = @((Get-FixtureId 201)); excludeLocations = @() }
        })
    )
    if ($day -ge 6) {
        $t['entra/conditional-access-policy'].Add((& $ca 105 'Require phishing-resistant MFA for admins' 'enabledForReportingButNotEnforced' 'mfa' {
            param($p) $p.conditions.users.includeUsers = @(); $p.conditions.users.includeRoles = @('62e90394-69f5-4237-9190-012177145e10')
            $p.grantControls.builtInControls = @(); $p.grantControls.authenticationStrength = [ordered]@{ id = '00000000-0000-0000-0000-000000000004'; displayName = 'Phishing-resistant MFA' }
        }))
    }
    if ($day -ge 12) {
        # Day 12: someone turns the MFA policy to report-only. This is the change drift is for.
        $t['entra/conditional-access-policy'][0].object.state = 'enabledForReportingButNotEnforced'
    }

    $locations = [System.Collections.Generic.List[object]]::new()
    $locations.Add(@{ key = Get-FixtureId 201; name = 'Blocked countries'; object = [ordered]@{
        '@odata.type' = '#microsoft.graph.countryNamedLocation'; id = Get-FixtureId 201; displayName = 'Blocked countries'
        countriesAndRegions = $(if ($day -ge 3) { @('KP', 'IR', 'RU', 'BY') } else { @('KP', 'IR', 'RU') }); includeUnknownCountriesAndRegions = $false
        createdDateTime = '2026-03-01T09:00:00Z'; modifiedDateTime = '2026-12-01T09:00:00Z' } })
    $locations.Add(@{ key = Get-FixtureId 202; name = 'Sydney office'; object = [ordered]@{
        '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = Get-FixtureId 202; displayName = 'Sydney office'; isTrusted = $true
        ipRanges = @([ordered]@{ '@odata.type' = '#microsoft.graph.iPv4CidrRange'; cidrAddress = '203.0.113.0/24' }) } })
    if ($day -lt 8) {
        $locations.Add(@{ key = Get-FixtureId 203; name = 'Old Melbourne office'; object = [ordered]@{
            '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = Get-FixtureId 203; displayName = 'Old Melbourne office'; isTrusted = $true
            ipRanges = @([ordered]@{ '@odata.type' = '#microsoft.graph.iPv4CidrRange'; cidrAddress = '198.51.100.0/24' }) } })
    }
    $t['entra/named-location-policy'] = $locations

    $t['entra/authentication-method-policy'] = @(@{ key = ''; name = 'Authentication Methods Policy'; object = [ordered]@{
        id = 'authenticationMethodsPolicy'; displayName = 'Authentication Methods Policy'; policyMigrationState = 'migrationComplete'
        lastModifiedDateTime = "2026-12-$('{0:d2}' -f (1 + $day))T00:00:00Z"
        registrationEnforcement = [ordered]@{ authenticationMethodsRegistrationCampaign = [ordered]@{ state = 'enabled'; snoozeDurationInDays = $(if ($day -ge 10) { 3 } else { 1 }) } }
        authenticationMethodConfigurations = @(
            [ordered]@{ id = 'Fido2'; state = 'enabled'; isAttestationEnforced = $true },
            [ordered]@{ id = 'MicrosoftAuthenticator'; state = 'enabled'; numberMatchingRequiredState = 'enabled' },
            [ordered]@{ id = 'Sms'; state = $(if ($day -ge 2) { 'disabled' } else { 'enabled' }) },
            [ordered]@{ id = 'TemporaryAccessPass'; state = 'enabled'; defaultLifetimeInMinutes = 60 }
        ) } })
    $t['entra/authorization-policy'] = @(@{ key = ''; name = 'Authorization Policy'; object = [ordered]@{
        id = 'authorizationPolicy'; displayName = 'Authorization Policy'; allowInvitesFrom = 'adminsAndGuestInviters'
        allowedToSignUpEmailBasedSubscriptions = $false; blockMsolPowerShell = $true; guestUserRoleId = '2af84b1e-32c8-42b7-82bc-daa82404023b'
        defaultUserRolePermissions = [ordered]@{ allowedToCreateApps = $false; allowedToCreateSecurityGroups = $false; allowedToReadOtherUsers = $true; allowedToCreateTenants = $false } } })
    $t['entra/security-defaults'] = @(@{ key = ''; name = 'Security Defaults'; object = [ordered]@{ id = '00000000-0000-0000-0000-000000000005'; displayName = 'Security Defaults'; isEnabled = $false } })
    $t['entra/cross-tenant-access-policy-configuration-default'] = @(@{ key = ''; name = 'Cross-tenant access default'; object = [ordered]@{
        isServiceDefault = $false
        inboundTrust = [ordered]@{ isMfaAccepted = $(if ($day -ge 7) { $true } else { $false }); isCompliantDeviceAccepted = $false; isHybridAzureADJoinedDeviceAccepted = $false }
        b2bCollaborationInbound = [ordered]@{ usersAndGroups = [ordered]@{ accessType = 'allowed'; targets = @([ordered]@{ target = 'AllUsers'; targetType = 'user' }) } } } })
    $t['entra/role-definition'] = @(@{ key = Get-FixtureId 301; name = 'Helpdesk password reset'; object = [ordered]@{
        id = Get-FixtureId 301; displayName = 'Helpdesk password reset'; isBuiltIn = $false; isEnabled = $true
        rolePermissions = @([ordered]@{ allowedResourceActions = @('microsoft.directory/users/password/update', 'microsoft.directory/users/basic/read') }) } })
    $t['entra/group-lifecycle-policy'] = @(@{ key = Get-FixtureId 302; name = 'Group expiration'; object = [ordered]@{ id = Get-FixtureId 302; groupLifetimeInDays = 180; managedGroupTypes = 'All'; alternateNotificationEmails = 'it@contoso.example' } })

    # Intune
    $compliance = { param($n, $name, $odata, $settings, $assign)
        $o = [ordered]@{ '@odata.type' = $odata; id = Get-FixtureId $n; displayName = $name; version = 1 + $day; createdDateTime = '2026-04-01T00:00:00Z'; lastModifiedDateTime = '2026-12-01T00:00:00Z' }
        foreach ($k in $settings.Keys) { $o[$k] = $settings[$k] }
        $o.assignments = @($assign | ForEach-Object { [ordered]@{ id = "$(Get-FixtureId $n)_$_"; target = [ordered]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $_ } } })
        @{ key = $o.id; name = $name; object = $o }
    }
    $t['intune/device-compliance-policy'] = @(
        (& $compliance 401 'Windows 11 baseline compliance' '#microsoft.graph.windows10CompliancePolicy' ([ordered]@{
            bitLockerEnabled = $true; secureBootEnabled = $true; osMinimumVersion = $(if ($day -ge 11) { '10.0.22621' } else { '10.0.22631' })
            passwordRequired = $true; passwordMinimumLength = 12; defenderEnabled = $true; deviceThreatProtectionRequiredSecurityLevel = 'medium' }) @($groups.allStaff)),
        (& $compliance 402 'iOS compliance' '#microsoft.graph.iosCompliancePolicy' ([ordered]@{ passcodeRequired = $true; passcodeMinimumLength = 6; osMinimumVersion = '17.0'; securityBlockJailbrokenDevices = $true }) @($groups.allStaff)),
        (& $compliance 403 'macOS compliance' '#microsoft.graph.macOSCompliancePolicy' ([ordered]@{ systemIntegrityProtectionEnabled = $true; storageRequireEncryption = $true; firewallEnabled = $(if ($day -ge 5) { $true } else { $false }) }) @($groups.allStaff))
    )
    $t['intune/configuration-policy'] = [System.Collections.Generic.List[object]]@(
        @{ key = Get-FixtureId 501; name = 'Defender Antivirus'; object = [ordered]@{ id = Get-FixtureId 501; name = 'Defender Antivirus'; platforms = 'windows10'; technologies = 'mdm,microsoftSense'; settingCount = 3; isAssigned = $true
            settings = @(
                [ordered]@{ id = '0'; settingInstance = [ordered]@{ settingDefinitionId = 'device_vendor_msft_policy_config_defender_allowrealtimemonitoring'; choiceSettingValue = [ordered]@{ value = 'device_vendor_msft_policy_config_defender_allowrealtimemonitoring_1' } } },
                [ordered]@{ id = '1'; settingInstance = [ordered]@{ settingDefinitionId = 'device_vendor_msft_policy_config_defender_puaprotection'; choiceSettingValue = [ordered]@{ value = $(if ($day -ge 10) { 'device_vendor_msft_policy_config_defender_puaprotection_2' } else { 'device_vendor_msft_policy_config_defender_puaprotection_1' }) } } }
            )
            assignments = @([ordered]@{ id = 'a1'; target = [ordered]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $groups.devices } }) } },
        @{ key = Get-FixtureId 502; name = 'BitLocker'; object = [ordered]@{ id = Get-FixtureId 502; name = 'BitLocker'; platforms = 'windows10'; technologies = 'mdm'; settingCount = 1; isAssigned = $true
            settings = @([ordered]@{ id = '0'; settingInstance = [ordered]@{ settingDefinitionId = 'device_vendor_msft_bitlocker_requiredeviceencryption'; choiceSettingValue = [ordered]@{ value = 'device_vendor_msft_bitlocker_requiredeviceencryption_1' } } })
            assignments = @([ordered]@{ id = 'a1'; target = [ordered]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $groups.devices } }) } }
    )
    if ($day -ge 5) {
        $t['intune/configuration-policy'].Add(@{ key = Get-FixtureId 503; name = 'Edge security baseline'; object = [ordered]@{ id = Get-FixtureId 503; name = 'Edge security baseline'; platforms = 'windows10'; technologies = 'mdm'; settingCount = 1; isAssigned = $($day -ge 7)
            settings = @([ordered]@{ id = '0'; settingInstance = [ordered]@{ settingDefinitionId = 'device_vendor_msft_policy_config_microsoft_edge~policy~microsoft_edge_smartscreenenabled'; choiceSettingValue = [ordered]@{ value = 'enabled' } } })
            assignments = @(if ($day -ge 7) { [ordered]@{ id = 'a1'; target = [ordered]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $groups.pilot } } }) } })
    }
    $t['intune/app-protection-policy-ios'] = @(@{ key = 'T_' + (Get-FixtureId 601); name = 'Protect corporate data on iOS'; object = [ordered]@{ id = 'T_' + (Get-FixtureId 601); displayName = 'Protect corporate data on iOS'
        allowedDataStorageLocations = @('oneDriveForBusiness', 'sharePoint'); dataBackupBlocked = $true; pinRequired = $true; minimumPinLength = $(if ($day -ge 8) { 4 } else { 6 }); periodOfflineBeforeWipeIsEnforced = 'P90D' } })
    $t['intune/app-protection-policy-android'] = @(@{ key = 'T_' + (Get-FixtureId 602); name = 'Protect corporate data on Android'; object = [ordered]@{ id = 'T_' + (Get-FixtureId 602); displayName = 'Protect corporate data on Android'
        dataBackupBlocked = $true; pinRequired = $true; minimumPinLength = 6; screenCaptureBlocked = $true } })
    $t['intune/windows-autopilot-deployment-profile'] = @(@{ key = Get-FixtureId 701; name = 'Corporate Autopilot'; object = [ordered]@{ id = Get-FixtureId 701; displayName = 'Corporate Autopilot'; deviceNameTemplate = 'CON-%SERIAL%'; language = 'os-default'
        outOfBoxExperienceSetting = [ordered]@{ privacySettingsHidden = $true; userType = 'standard'; deviceUsageType = 'singleUser'; skipKeyboardSelectionPage = $true } } })
    $t['intune/device-and-app-management-assignment-filter'] = @(@{ key = Get-FixtureId 702; name = 'Corporate Windows devices'; object = [ordered]@{ id = Get-FixtureId 702; displayName = 'Corporate Windows devices'; platform = 'windows10AndLater'; rule = '(device.deviceOwnership -eq "Corporate")' } })
    $t['intune/role-scope-tag'] = @(@{ key = '0'; name = 'Default'; object = [ordered]@{ id = '0'; displayName = 'Default'; isBuiltIn = $true } })
    $t['intune/device-management-settings'] = @(@{ key = ''; name = 'Intune tenant settings'; object = [ordered]@{ deviceComplianceCheckinThresholdDays = 30; isScheduledActionEnabled = $true; secureByDefault = $true } })

    # Others
    $t['global-secure-access/forwarding-profile'] = @(@{ key = Get-FixtureId 801; name = 'Microsoft traffic profile'; object = [ordered]@{ id = Get-FixtureId 801; name = 'Microsoft traffic profile'; trafficForwardingType = 'm365'; state = $(if ($day -ge 1) { 'enabled' } else { 'disabled' }) } })
    $t['copilot/limited-mode'] = @(@{ key = ''; name = 'Copilot limited mode'; object = [ordered]@{ isEnabledForGroup = $false; groupId = $null } })
    $t['sharepoint/sharepoint-settings'] = @(@{ key = ''; name = 'SharePoint settings'; object = [ordered]@{ sharingCapability = $(if ($day -ge 13) { 'externalUserAndGuestSharing' } else { 'externalUserSharingOnly' }); isLegacyAuthProtocolsEnabled = $false; idleSessionSignOut = [ordered]@{ isEnabled = $true; signOutAfterInSeconds = 3600 } } })
    $t['graph/forms-settings'] = @(@{ key = ''; name = 'Forms settings'; object = [ordered]@{ isExternalSendFormEnabled = $false; isPhishingScanEnabled = $true; isRecordIdentityByDefaultEnabled = $true } })
    $t
}

$snapshotIds = [System.Collections.Generic.List[string]]::new()
for ($day = 0; $day -lt $Days; $day++) {
    $started = $LastDay.AddDays($day - $Days + 1).AddHours(2).AddMinutes(10)
    $id = [Maester.Engine.Backup.MtBackupStore]::NewSnapshotId($started, $TenantId)
    $snapshotIds.Add($id)
    if ($store.SnapshotExists($id)) { continue }
    $tenant = Get-FixtureTenant $day
    $types = foreach ($name in $catalogueTypes) {
        if ($gaps.ContainsKey($name)) { [ordered]@{ type = $name; status = $gaps[$name].status; count = 0; objects = @() }; continue }
        if (-not $typeInfo.Contains($name)) { [ordered]@{ type = $name; status = 'skipped'; count = 0; objects = @() }; continue }
        $apiVersion, $sourcePath, $volatile = $typeInfo[$name]
        $objects = @(foreach ($o in @($tenant[$name])) {
                if (-not $o) { continue }
                $json = $o.object | ConvertTo-Json -Depth 20 -Compress
                $ref = $store.WriteObject($name, $apiVersion, $sourcePath, $o.key, $o.name, $json, [string[]]@($volatile))
                [ordered]@{ key = $ref.Key; name = $ref.Name; sha256 = $ref.Sha256; contentHash = $ref.ContentHash }
            })
        [ordered]@{ type = $name; status = 'complete'; count = $objects.Count; objects = $objects }
    }
    $manifest = [ordered]@{
        formatVersion = '1.0.0'; snapshotId = $id; tenantId = $TenantId
        startedAt = $started.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant); completedAt = $started.AddSeconds(74).ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
        maesterVersion = '3.1.0-rc15'; status = 'partial'; types = @($types)
        gaps = @($gaps.Keys | Sort-Object | ForEach-Object { [ordered]@{ type = $_; key = $null; reason = $gaps[$_].status; detail = $gaps[$_].detail } })
    }
    $null = $store.WriteManifest(($manifest | ConvertTo-Json -Depth 20))
    Write-Verbose "Wrote $id"
}

[pscustomobject]@{
    Path        = $store.Root
    TenantId    = $TenantId
    SnapshotIds = [string[]]$snapshotIds
}
