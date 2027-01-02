function Test-MtEntraAgentSponsor {
    <#
    .SYNOPSIS
    Finds Agent Identities, Blueprint Principals, and Blueprints without assigned, active sponsors.
    .DESCRIPTION
    Checks that every Agent Identity, Agent Identity Blueprint Principal, and Agent Identity Blueprint
    has at least one assigned business sponsor. Sponsors provide organizational accountability and oversee
    the purpose and ongoing business justification for AI agents in the tenant.

    Each object has its own sponsors: one on a blueprint doesn't cover the agent identities created from it.
    .EXAMPLE
    Test-MtEntraAgentSponsor
    .LINK
    https://maester.dev/docs/commands/Test-MtEntraAgentSponsor
    .LINK
    https://learn.microsoft.com/graph/api/agentidentity-list-sponsors?view=graph-rest-1.0
    .LINK
    https://learn.microsoft.com/graph/api/agentidentityblueprint-list-sponsors?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id = 'MT.1205',
        Title = 'Agent Identities, Blueprint Principals, and Blueprints should have assigned sponsors (Preview).',
        Product = 'entra',
        Feature = 'agent-identities',
        Area = 'ai',
        ResourceType = 'Agent',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'None',
        Control = 'nist-800-53-r5:AC-2',
        Service = 'Graph',
        Lifecycle = 'Preview',
        LongRunning,
        Author = 'agnivesh',
        Contributor = ('FiraSenax', 'julien-ly')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $ObjectKinds = @(
        @{
            Type     = 'Agent Identity'
            List     = 'servicePrincipals/microsoft.graph.agentIdentity'
            Sponsors = 'servicePrincipals/{0}/microsoft.graph.agentIdentity/sponsors'
        }
        @{
            Type     = 'Blueprint Principal'
            List     = 'servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal'
            Sponsors = 'servicePrincipals/{0}/microsoft.graph.agentIdentityBlueprintPrincipal/sponsors'
        }
        @{
            Type     = 'Agent Blueprint'
            List     = 'applications/microsoft.graph.agentIdentityBlueprint'
            Sponsors = 'applications/{0}/microsoft.graph.agentIdentityBlueprint/sponsors'
        }
    )
    $UnreadableReason = 'The account status of its sponsor cannot be read.'
    $CheckedObjects = 0
    $SponsorlessObjects = [System.Collections.Generic.List[pscustomobject]]::new()

    try {
        foreach ($Kind in $ObjectKinds) {
            # MT.1286 sends the same requests. With the same properties in the same order, a run asks Graph only once.
            $Objects = @(
                Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri $Kind.List -Select @('id', 'displayName')
            )
            Write-Verbose "Reading the sponsors of $($Objects.Count) object(s) of type '$($Kind.Type)'."

            foreach ($Object in $Objects) {
                $ObjectId = [string]$Object.id
                if ([string]::IsNullOrWhiteSpace($ObjectId)) { continue }
                $CheckedObjects++

                $Sponsors = @(
                    Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri ($Kind.Sponsors -f $ObjectId) `
                        -Select @('id', 'displayName', 'userPrincipalName', 'accountEnabled')
                )

                # A group has no account status. Graph also leaves it out for a user that the connection cannot read.
                $Disabled = @($Sponsors | Where-Object { $_.accountEnabled -eq $false })
                $Unreadable = @($Sponsors | Where-Object { $null -eq $_.accountEnabled -and $_.'@odata.type' -eq '#microsoft.graph.user' })

                if ($Sponsors.Count -eq 0) {
                    $Reason = 'No sponsors are assigned.'
                } elseif ($Disabled.Count -eq $Sponsors.Count) {
                    $Reason = 'All assigned sponsors are disabled accounts.'
                } elseif ($Disabled.Count + $Unreadable.Count -eq $Sponsors.Count) {
                    $Reason = $UnreadableReason
                } else {
                    continue
                }

                $SponsorlessObjects.Add([pscustomobject]@{
                    ObjectId    = $ObjectId
                    DisplayName = [string]$Object.displayName
                    ObjectType  = $Kind.Type
                    Reason      = $Reason
                })
            }
        }

        if ($CheckedObjects -eq 0) {
            # Nothing to evaluate: no sponsor is missing because there is no Agent ID object.
            Add-MtTestResultDetail -SkippedBecause NotApplicable -Result 'No Agent Identity, Blueprint Principal or Blueprint exists in this tenant.'
            return $null
        }

        if ($SponsorlessObjects.Count -eq 0) {
            Add-MtTestResultDetail -Result (
                'Well done. All Agent Identities, Blueprint Principals, and Blueprints have assigned sponsors.'
            )
            return $true
        }

        $UnreadableCount = @($SponsorlessObjects | Where-Object { $_.Reason -eq $UnreadableReason }).Count
        $MissingCount = $SponsorlessObjects.Count - $UnreadableCount
        $Sentences = @(
            if ($MissingCount -gt 0) { "Found $MissingCount Agent ID object(s) without assigned, active sponsors." }
            if ($UnreadableCount -gt 0) { "For $UnreadableCount Agent ID object(s), check that a sponsor is an enabled account: Microsoft Graph did not return its status." }
        )
        $Result = $Sentences -join ' '
        $Result += "`n`n| Object ID | Display name | Object type | Reason |"
        $Result += "`n| --- | --- | --- | --- |"
        foreach ($Item in $SponsorlessObjects) {
            $DisplayName = [string]$Item.DisplayName
            if ([string]::IsNullOrWhiteSpace($DisplayName)) { $DisplayName = '(unnamed)' }
            $DisplayName = Get-MtSafeMarkdown -Text $DisplayName
            $Reason = Get-MtSafeMarkdown -Text ([string]$Item.Reason)
            $Result += "`n| $($Item.ObjectId) | $DisplayName | $($Item.ObjectType) | $Reason |"
        }

        if ($MissingCount -eq 0) {
            Add-MtTestResultDetail -Result $Result -Severity 'Medium' -Investigate
            return $null
        }

        Add-MtTestResultDetail -Result $Result -Severity 'Medium'
        return $false
    } catch {
        $ErrorRecord = $_
    }

    if ($ErrorRecord.Exception.Message -match '(?i)403|forbidden|authorization') {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
    } else {
        Add-MtTestResultDetail -SkippedBecause Error -SkippedError $ErrorRecord
    }
    return $null
}
