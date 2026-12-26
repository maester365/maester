function Test-MtCisMicrosoftServicePrincipalCredential {
    <#
    .SYNOPSIS
        Checks that Microsoft-owned service principals have no credentials configured.

    .DESCRIPTION
        Reads the service principals whose appOwnerOrganizationId is Microsoft's tenant
        (f8cdef31-a31e-4b4a-93e4-5f571e91255a) and fails when any of them has a password or key credential; expired
        credentials count too. A certificate (AsymmetricX509Cert) on Office 365 SharePoint Online
        (00000003-0000-0ff1-ce00-000000000000) can be the STS signing certificate of a SharePoint hybrid farm, which CIS
        accepts but Graph cannot confirm, so it is listed and the result asks for investigation.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.5.8, L1)

    .EXAMPLE
        Test-MtCisMicrosoftServicePrincipalCredential

        Returns true if no Microsoft-owned service principal has a credential.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.5.8
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.5.8',
        Title = 'Ensure Microsoft-owned service principals don''t have credentials configured',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'ServicePrincipal',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1098.001',
        Control = ('cis-m365:5.1.5.8', 'nist-800-53-r5:IA-5'),
        Service = 'Graph',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $microsoftTenantId = 'f8cdef31-a31e-4b4a-93e4-5f571e91255a'
    $sharePointOnlineAppId = '00000003-0000-0ff1-ce00-000000000000'

    Write-Verbose 'Getting the Microsoft-owned service principals...'
    $params = @{
        RelativeUri     = 'servicePrincipals'
        Filter          = "appOwnerOrganizationId eq $microsoftTenantId"
        Select          = 'id,appId,displayName,passwordCredentials,keyCredentials'
        QueryParameters = @{ '$count' = 'true' }
    }
    $servicePrincipals = @(Invoke-MtGraphRequest @params)
    if ($servicePrincipals.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'No Microsoft-owned service principals were returned, so the credentials could not be checked.'
        return $null
    }

    $rows = foreach ($sp in $servicePrincipals) {
        $credentials = @(
            @($sp.passwordCredentials | Where-Object { $_ }) | ForEach-Object { [pscustomobject]@{ Type = 'Password'; KeyId = $_.keyId; End = $_.endDateTime } }
            @($sp.keyCredentials | Where-Object { $_ }) | ForEach-Object { [pscustomobject]@{ Type = $_.type; KeyId = $_.keyId; End = $_.endDateTime } }
        )
        foreach ($credential in $credentials) {
            # A SharePoint hybrid farm's STS signing certificate is the only credential CIS accepts.
            $hybridCandidate = $sp.appId -eq $sharePointOnlineAppId -and $credential.Type -eq 'AsymmetricX509Cert'
            [pscustomobject]@{
                Name        = $sp.displayName
                AppId       = $sp.appId
                Type        = $credential.Type
                KeyId       = $credential.KeyId
                End         = $credential.End
                Investigate = $hybridCandidate
            }
        }
    }
    $rows = @($rows)
    $failing = @($rows | Where-Object { -not $_.Investigate })
    $testResult = $failing.Count -eq 0
    $investigate = $testResult -and $rows.Count -gt 0

    if ($rows.Count -eq 0) {
        $testResultMarkdown = "Well done. None of the $($servicePrincipals.Count) Microsoft-owned service principals has a credential."
    } else {
        $testResultMarkdown = if ($investigate) {
            "Only Office 365 SharePoint Online has a certificate. CIS accepts it only when it is the current STS signing certificate of a SharePoint Server farm in an active hybrid configuration: confirm that, or remove it.`n`n"
        } else {
            "$($failing.Count) credential(s) are configured on Microsoft-owned service principals. Remove them: an attacker who adds a credential to a Microsoft application can act with its permissions.`n`n"
        }
        $testResultMarkdown += "| Service principal | Application ID | Credential type | Key ID | Expires | Result |`n"
        $testResultMarkdown += "| --- | --- | --- | --- | --- | --- |`n"
        foreach ($row in $rows) {
            $testResultMarkdown += "| $(Get-MtSafeMarkdown $row.Name) | $($row.AppId) | $($row.Type) | $($row.KeyId) | $($row.End) | $(if ($row.Investigate) { '🔍 Investigate' } else { '❌ Fail' }) |`n"
        }
    }

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
