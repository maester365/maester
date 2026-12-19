function Test-MtCisaPasswordExpiration {
    <#
    .SYNOPSIS
    Checks if passwords are set to not expire

    .DESCRIPTION
    User passwords SHALL NOT expire.

    .EXAMPLE
    Test-MtCisaPasswordExpiration

    Returns true if all verified managed domains have password expiration configured
    to be of 100 years or greater

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaPasswordExpiration
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.6.1',
        Title = 'User passwords SHALL NOT expire.',
        Product = 'entra',
        RelatedProduct = 'microsoft-365',
        Feature = 'password-protection',
        Area = 'authentication',
        ResourceType = 'Domain',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'None',
        Control = 'cisa-scuba:MS.AAD.6.1',
        Service = 'Graph',
        Author = 'soulemike',
        Contributor = ('michaelmsonne', 'jed-exotic', 'brianreidc7')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $result = Invoke-MtGraphRequest -RelativeUri "domains" -ApiVersion v1.0

    #Would need to validate management API is configured
    #https://admin.microsoft.com/admin/api/Settings/security/passwordpolicy
    #"NeverExpire": true

    #Would need to validate user level passwordPolicies
    #$users = Get-MgUser -All -Property PasswordPolicies
    #$users|?{$_.PasswordPolicies -like "*DisablePasswordExpiration*"}

    $verifiedDomains = $result | Where-Object isVerified

    $managedDomains = $verifiedDomains | Where-Object authenticationType -eq "Managed"
    $legacyManagedDomains = $managedDomains | Where-Object {
        $supportedServices = @($_.supportedServices)
        ($supportedServices.Count -eq 1) -and ($supportedServices -contains "SharePoint")
    }
    $applicableManagedDomains = $managedDomains | Where-Object {
        $_.id -notin $legacyManagedDomains.id
    }
    $noPasswordExpiryPeriodInDays = [int]::MaxValue

    # A subdomain (isRoot false) cannot set its own password policy: Graph returns null for it and refuses a
    # change with OperationNotAllowedOnNonRootDomain. It uses the policy of its root domain, the longest root
    # domain in the tenant that the subdomain's name ends with (issue 2918).
    $rootDomains = @($result | Where-Object { $_.isRoot -ne $false } | Sort-Object { $_.id.Length } -Descending)
    $policyDomain = @{}
    foreach ($domain in $result) {
        $policyDomain[$domain.id] = $domain
        if ($domain.isRoot -eq $false) {
            $root = $rootDomains | Where-Object { $domain.id.EndsWith(".$($_.id)", [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
            if ($root) { $policyDomain[$domain.id] = $root }
        }
    }

    # Password expiration is compliant only when it is explicitly set to never expire.
    $compliantDomains = $applicableManagedDomains | Where-Object {
        $passwordValidityPeriodInDays = 0
        $domainPasswordValidityPeriodInDays = $policyDomain[$_.id].PasswordValidityPeriodInDays

        if (($null -eq $domainPasswordValidityPeriodInDays) -or ($domainPasswordValidityPeriodInDays -is [bool])) {
            return $false
        }

        if (-not [int]::TryParse($domainPasswordValidityPeriodInDays.ToString(), [ref]$passwordValidityPeriodInDays)) {
            return $false
        }

        return $passwordValidityPeriodInDays -eq $noPasswordExpiryPeriodInDays
    }

    $testResult = ($applicableManagedDomains | Measure-Object).Count - ($compliantDomains | Measure-Object).Count -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant password expiration policy is set to never expire.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "Your tenant has 1 or more managed domains where password expiration is not explicitly set to never expire.`n`n%TestResult%"
    }

    $pass = "✅ Pass"
    $fail = "❌ Fail"
    $skip = "🗄️ Skipped"
    $default = "✔️"

    $resultDetails = "| Domain (Default) | Verified | Type | Validation | Reason |`n"
    $resultDetails += "| --- | --- | --- | --- | --- |`n"
    foreach($domain in $result){
        if($domain.isDefault){
            $isDefault = "$($domain.id) ($default)"
        }else{
            $isDefault = "$($domain.id) ()"
        }
        if($domain.isVerified){
            $isVerified = "Verified"
        }else{
            $isVerified = "Unverified"
        }
        if($domain.id -in $compliantDomains.id){
            $testValue = $pass
            $reason = ""
            if ($policyDomain[$domain.id].id -ne $domain.id) {
                $reason = "Uses the policy of its root domain $($policyDomain[$domain.id].id)"
            }
        }elseif($domain.authenticationType -eq "Federated"){
            $testValue = $skip
            $reason = "Federated domain"
        }elseif($domain.id -in $legacyManagedDomains.id){
            $testValue = $skip
            $reason = "Legacy SharePoint-only domain"
        }elseif($isVerified -eq "Unverified"){
            $testValue = $skip
            $reason = "Unverified domain"
        }else{
            $testValue = $fail
            $reason = "Password expiration is not explicitly set to never expire"
            if ($policyDomain[$domain.id].id -ne $domain.id) {
                $reason += " on its root domain $($policyDomain[$domain.id].id)"
            }
        }

        $resultDetails += "| $isDefault | $isVerified | $($domain.authenticationType) | $testValue | $reason |`n"
    }

    $testResultMarkdown = $testResultMarkdown -replace "%TestResult%", $resultDetails

    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
