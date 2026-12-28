function Test-MtForeignServicePrincipalCredential {
    <#
    .SYNOPSIS
    Finds service principals of applications owned by another tenant that hold a valid credential.

    .DESCRIPTION
    A service principal is the local copy of an application. When the application is registered in another
    tenant, by a vendor or by Microsoft, its credentials belong on the application in that tenant. A secret or
    certificate added in this tenant on the service principal lets whoever holds it sign in as that application,
    with every application permission and role this tenant granted to it. The vendor never needs such a
    credential, so it is a persistence pattern after a compromise.

    This check reads every service principal and keeps those whose owner tenant is not this tenant, Microsoft
    first-party apps included, that hold at least one password or certificate credential that has not expired.
    Managed identities are ignored. A SAML token signing certificate is not a sign-in credential and is ignored,
    with the password that protects its private key.

    It fails when such a service principal exists and lists, for each one, its credentials and the application
    permissions granted to it. A service principal that holds a sensitive Microsoft Graph application permission
    is rated High, any other Medium.

    It also reads the tenant's default app management policy (beta) for Block foreign service principal
    credentials, which refuses new credentials on such service principals. That state does not change the result,
    since the policy leaves existing credentials valid: when the restriction is not enforced, the result says so.

    .EXAMPLE
    Test-MtForeignServicePrincipalCredential

    Returns true if no service principal of another tenant's application holds a valid credential.

    .LINK
    https://maester.dev/docs/commands/Test-MtForeignServicePrincipalCredential

    .LINK
    https://learn.microsoft.com/entra/identity-platform/service-principal-credential-restrictions
    #>
    [MaesterTest(
        Id = 'MT.1290',
        Title = 'Service principals of applications owned by another tenant should not hold credentials.',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'ServicePrincipal',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = ('T1098.001', 'T1078.004'),
        Service = 'Graph',
        Permission = ('Graph:Scope:Application.Read.All', 'Graph:Scope:Policy.Read.All'),
        Author = 'bastienperez'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Service principals (object ID or app ID) whose credential is known and accepted, such as an Exchange hybrid certificate.
        [MaesterParameter(Kind = 'Entra.ServicePrincipal')]
        [string[]] $ExcludedServicePrincipals = @()
    )

    # Microsoft Graph application permissions that make a credential on a foreign app a path to tenant takeover or data access.
    $SensitivePermissions = @(
        'Directory.ReadWrite.All'
        'RoleManagement.ReadWrite.Directory'
        'Application.ReadWrite.All'
        'AppRoleAssignment.ReadWrite.All'
        'Mail.ReadWrite'
        'Files.ReadWrite.All'
        'User.ReadWrite.All'
    )
    $MicrosoftGraphAppId = '00000003-0000-0000-c000-000000000000'

    $TenantId = [string](Get-MgContext).TenantId
    $Now = (Get-Date).ToUniversalTime()

    # Block foreign service principal credentials refuses new credentials only, so it does not change the result.
    # The default app management policy is read from beta, where the restriction is exposed.
    # Without -IncludeUnknownEnumMembers, Microsoft Graph returns report mode (audit) as unknownFutureValue.
    $PolicyDoc = 'https://learn.microsoft.com/entra/identity-platform/service-principal-credential-restrictions'
    $PolicyState = 'Unknown'
    try {
        $AppPolicy = Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri 'policies/defaultAppManagementPolicy' -IncludeUnknownEnumMembers -ErrorAction Stop
        if ($null -ne $AppPolicy) {
            $Restriction = $AppPolicy.servicePrincipalRestrictions.credentials.foreignServicePrincipalCredentialAddition
            $PolicyState = switch ([string]$Restriction.state) {
                { $AppPolicy.isEnabled -eq $false } { 'PolicyOff'; break }
                'enabled' { 'Enforced'; break }
                'audit' { 'Audit'; break }
                'disabled' { 'Off'; break }
                default { 'NotSet' }
            }
        }
    } catch {
        Write-Verbose -Message "The default app management policy could not be read: $($_.Exception.Message)"
    }
    $PolicyText = switch ($PolicyState) {
        'Enforced' { $null }
        'Audit' { 'Block foreign service principal credentials is in report mode: a new credential on a service principal of another organisation is logged, not refused.' }
        'Off' { 'Block foreign service principal credentials is off: a credential can be added to a service principal of another organisation.' }
        'NotSet' { 'Block foreign service principal credentials is not set on this tenant yet. Microsoft turns it on gradually from 7 December 2026. Until then, a credential can be added to a service principal of another organisation.' }
        'PolicyOff' { 'The default app management policy of the tenant is off, so Block foreign service principal credentials does not apply.' }
        default { 'The state of Block foreign service principal credentials could not be read (Policy.Read.All is needed).' }
    }
    $PolicyNotice = if ($PolicyText) { "`n`n$PolicyText [Microsoft announcement]($PolicyDoc)" } else { '' }

    $ServicePrincipals = @(
        Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals' `
            -Select @('id', 'appId', 'displayName', 'appOwnerOrganizationId', 'servicePrincipalType', 'preferredSingleSignOnMode', 'preferredTokenSigningKeyThumbprint', 'passwordCredentials', 'keyCredentials')
    )

    $Findings = @(
        foreach ($ServicePrincipal in $ServicePrincipals) {
            $OwnerTenantId = [string]$ServicePrincipal.appOwnerOrganizationId
            if (-not $OwnerTenantId -or $OwnerTenantId -eq $TenantId) { continue }
            if ($ServicePrincipal.servicePrincipalType -eq 'ManagedIdentity') { continue }
            if ([string]$ServicePrincipal.id -in $ExcludedServicePrincipals -or [string]$ServicePrincipal.appId -in $ExcludedServicePrincipals) { continue }

            # A SAML signing certificate is a Sign key, its public half a Verify key with the same identifier, and the
            # password of its private key a password credential with that identifier too. None of them signs in.
            # Only skipped on a SAML service principal, for the signing certificate it uses: the identifier is free
            # text, so a credential could otherwise hide behind a Sign key it was given the identifier of.
            $SigningIds = @()
            # Strictly SAML: an app with no mode is not given the benefit of the doubt, so a credential cannot hide behind a
            # thumbprint set on a non-SAML app. An older SAML app with no mode is listed; exclude it once confirmed.
            if ($ServicePrincipal.preferredSingleSignOnMode -eq 'saml') {
                $Thumbprint = ([string]$ServicePrincipal.preferredTokenSigningKeyThumbprint).ToUpperInvariant()
                $SigningIds = @(
                    foreach ($SignKey in @($ServicePrincipal.keyCredentials | Where-Object { $_.usage -eq 'Sign' -and $_.customKeyIdentifier })) {
                        $KeyId = [string]$SignKey.customKeyIdentifier
                        $KeyHex = $null
                        try { $KeyHex = [System.BitConverter]::ToString([System.Convert]::FromBase64String($KeyId)).Replace('-', '') } catch { $KeyHex = $null }
                        if ($Thumbprint -and ($KeyHex -eq $Thumbprint -or $KeyId.ToUpperInvariant() -eq $Thumbprint)) { $KeyId }
                    }
                )
            }

            $Credentials = @(
                foreach ($Password in @($ServicePrincipal.passwordCredentials)) {
                    if ($null -eq $Password) { continue }
                    if ($Password.customKeyIdentifier -and [string]$Password.customKeyIdentifier -in $SigningIds) { continue }
                    if ($Password.endDateTime -and ([datetime]$Password.endDateTime).ToUniversalTime() -le $Now) { continue }
                    [pscustomobject]@{ Type = 'Secret'; Name = [string]$Password.displayName; Start = $Password.startDateTime; End = $Password.endDateTime }
                }
                foreach ($Key in @($ServicePrincipal.keyCredentials)) {
                    if ($null -eq $Key -or $Key.usage -eq 'Sign') { continue }
                    if ($Key.customKeyIdentifier -and [string]$Key.customKeyIdentifier -in $SigningIds) { continue }
                    if ($Key.endDateTime -and ([datetime]$Key.endDateTime).ToUniversalTime() -le $Now) { continue }
                    [pscustomobject]@{ Type = 'Certificate'; Name = [string]$Key.displayName; Start = $Key.startDateTime; End = $Key.endDateTime }
                }
            )
            if ($Credentials.Count -eq 0) { continue }

            [pscustomobject]@{
                ServicePrincipal = $ServicePrincipal
                OwnerTenantId    = $OwnerTenantId
                Credentials      = $Credentials
                Permissions      = @()
                Risk             = 'Medium'
            }
        }
    )

    if ($Findings.Count -eq 0) {
        Add-MtTestResultDetail -Result "Well done. No credential on a foreign application.$PolicyNotice"
        return $true
    }

    # Application permissions granted to each finding, with the names of the roles of each resource API.
    $Assignments = @{}
    foreach ($Finding in $Findings) {
        $Assignments[[string]$Finding.ServicePrincipal.id] = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$($Finding.ServicePrincipal.id)/appRoleAssignments" `
                -Select @('appRoleId', 'resourceId', 'resourceDisplayName')
        )
    }
    $ResourceIds = @($Assignments.Values | ForEach-Object { $_ } | ForEach-Object { [string]$_.resourceId } | Where-Object { $_ } | Sort-Object -Unique)
    $ResourceById = @{}
    if ($ResourceIds.Count -gt 0) {
        Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'servicePrincipals' -UniqueId $ResourceIds -Select @('id', 'appId', 'displayName', 'appRoles') |
            ForEach-Object { $ResourceById[[string]$_.id] = $_ }
    }

    foreach ($Finding in $Findings) {
        $Finding.Permissions = @(
            foreach ($Assignment in $Assignments[[string]$Finding.ServicePrincipal.id]) {
                $Resource = $ResourceById[[string]$Assignment.resourceId]
                $Role = if ($Resource) { $Resource.appRoles | Where-Object { [string]$_.id -eq [string]$Assignment.appRoleId } | Select-Object -First 1 }
                $RoleName = if ($Role) { [string]$Role.value } else { [string]$Assignment.appRoleId }
                if ($Resource -and $Resource.appId -eq $MicrosoftGraphAppId -and $RoleName -in $SensitivePermissions) { $Finding.Risk = 'High' }
                "$($Assignment.resourceDisplayName): $RoleName"
            }
        ) | Sort-Object -Unique
    }

    $Findings = @($Findings | Sort-Object -Property @{ Expression = { if ($_.Risk -eq 'High') { 0 } else { 1 } } }, @{ Expression = { [string]$_.ServicePrincipal.displayName } })
    $Table = "| Service principal | App ID | Owner tenant | Credentials | Application permissions | Risk |`n| --- | --- | --- | --- | --- | --- |"
    foreach ($Finding in $Findings) {
        $App = Get-MtLinkServicePrincipal -ServicePrincipal $Finding.ServicePrincipal
        $CredentialText = @(
            foreach ($Credential in $Finding.Credentials) {
                $Name = if ($Credential.Name) { $Credential.Name } else { 'no name' }
                $Start = if ($Credential.Start) { ([datetime]$Credential.Start).ToString('yyyy-MM-dd') } else { '?' }
                $End = if ($Credential.End) { ([datetime]$Credential.End).ToString('yyyy-MM-dd') } else { '?' }
                "$($Credential.Type) $Name ($Start to $End)"
            }
        ) -join '; '
        $PermissionText = if ($Finding.Permissions.Count -gt 0) { $Finding.Permissions -join '; ' } else { 'None' }
        $Table += "`n| $App | $($Finding.ServicePrincipal.appId) | $($Finding.OwnerTenantId) | $(Get-MtSafeMarkdown -Text $CredentialText) | $(Get-MtSafeMarkdown -Text $PermissionText) | $($Finding.Risk) |"
    }

    $HighCount = @($Findings | Where-Object { $_.Risk -eq 'High' }).Count
    $Result = "$($Findings.Count) service principal(s) of applications owned by another tenant hold a valid credential, $HighCount with a sensitive Microsoft Graph application permission."
    Add-MtTestResultDetail -Result "$Result$PolicyNotice`n`n$Table"
    return $false
}
