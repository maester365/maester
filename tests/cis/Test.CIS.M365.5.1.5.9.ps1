function Test-MtCisMicrosoftAdminAppAssignmentRequired {
    <#
    .SYNOPSIS
        Checks that user assignment is required for the Microsoft administrative and developer applications.

    .DESCRIPTION
        Reads the service principals of the eleven Microsoft first-party administrative and developer applications
        that CIS lists (Azure CLI, Azure PowerShell, Microsoft Graph Command Line Tools, Visual Studio and others).
        Each one must have a service principal in the tenant with appRoleAssignmentRequired set to true, or with
        sign-in disabled (accountEnabled false). An application without a service principal is not compliant,
        because assignment cannot be required for it. Who is assigned to each application is not evaluated.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.5.9, L2)

        MT.1186 checks a different list of applications and fails a disabled application that does not require
        assignment, which CIS accepts.

    .EXAMPLE
        Test-MtCisMicrosoftAdminAppAssignmentRequired

        Returns true if every application in scope requires user assignment or has sign-in disabled.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.5.9
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.5.9',
        Title = 'Ensure user assignment is required for Microsoft administrative and developer applications',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'ServicePrincipal',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1528', 'T1059.009'),
        Control = ('cis-m365:5.1.5.9', 'nist-800-53-r5:AC-3'),
        Service = 'Graph',
        Author = 'bastienperez'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # The applications in scope of CIS 5.1.5.9, by application ID.
    $applications = [ordered]@{
        '04b07795-8ddb-461a-bbee-02f9e1bf7b46' = 'Microsoft Azure CLI'
        '1950a258-227b-4e31-a9cf-717495945fc2' = 'Microsoft Azure PowerShell'
        '9bc3ab49-b65d-410a-85ad-de819febfddc' = 'Microsoft SharePoint Online Management Shell'
        '90f610bf-206d-4950-b61d-37fa6fd1b224' = 'Aadrm Admin Powershell'
        '1b730954-1685-4b74-9bfd-dac224a7b894' = 'Azure Active Directory PowerShell'
        'fb78d390-0c51-40cd-8e17-fdbfab77341b' = 'Microsoft Exchange REST API Based Powershell'
        '12128f48-ec9e-42f0-b203-ea49fb6af367' = 'MS Teams Powershell Cmdlets'
        '872cd9fa-d31f-45e0-9eab-6e460a02d1f1' = 'Visual Studio - Legacy'
        '04f0c124-f2bc-4f59-8241-bf6df9866bbd' = 'Visual Studio'
        'aebc6443-996d-45c2-90f0-388ff96faa56' = 'Visual Studio Code'
        '14d82eec-204b-4c2f-b7e8-296a70dab67e' = 'Microsoft Graph Command Line Tools'
    }

    Write-Verbose 'Getting the service principals of the Microsoft administrative and developer applications...'
    $filter = "appId in ('{0}')" -f (@($applications.Keys) -join "','")
    $servicePrincipals = @(Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' -Filter $filter -Select 'appId', 'displayName', 'appRoleAssignmentRequired', 'accountEnabled')

    $rows = foreach ($appId in $applications.Keys) {
        $servicePrincipal = $servicePrincipals | Where-Object { [string]$_.appId -eq $appId } | Select-Object -First 1
        $state = if (-not $servicePrincipal) {
            'No service principal'
        } elseif ($servicePrincipal.appRoleAssignmentRequired -eq $true) {
            'Assignment required'
        } elseif ($servicePrincipal.accountEnabled -eq $false) {
            'Sign-in disabled'
        } else {
            'Open to all users'
        }
        [pscustomobject]@{
            Name  = $applications[$appId]
            AppId = $appId
            State = $state
            Pass  = $state -in 'Assignment required', 'Sign-in disabled'
        }
    }
    $failed = @($rows | Where-Object { -not $_.Pass })
    $testResult = $failed.Count -eq 0

    $resultMd = "| Application | Application ID | State | Result |`n"
    $resultMd += "| --- | --- | --- | --- |`n"
    foreach ($row in ($rows | Sort-Object -Property Pass, Name)) {
        $resultMd += "| $($row.Name) | $($row.AppId) | $($row.State) | $(if ($row.Pass) { '✅ Pass' } else { '❌ Fail' }) |`n"
    }

    if ($testResult) {
        $testResultMarkdown = "Well done. All $($rows.Count) Microsoft administrative and developer applications require user assignment or have sign-in disabled.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$($failed.Count) of $($rows.Count) Microsoft administrative and developer applications do not require user assignment. An application without a service principal in the tenant counts, because assignment cannot be required for it.`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
