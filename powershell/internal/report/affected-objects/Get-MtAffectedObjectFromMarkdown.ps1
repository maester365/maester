function Get-MtAffectedObjectFromMarkdown {
    <#
    .SYNOPSIS
    Extracts object records from test result markdown by matching known portal deep-link patterns.

    .DESCRIPTION
    Post-hoc parser for existing Maester reports: recovers (System, Type, Id) from the
    finite set of admin-portal deep-link URL patterns used across the shipped checks.
    Works on any markdown string (ResultDetail.TestResult), requires no module session,
    and therefore also handles ad-hoc $portalLink sites that bypass Get-GraphObjectMarkdown.

    When the URL appears inside a markdown link `[name](url)` (optionally with a title,
    `[name](url "title")`), the display name is captured too, with markdown escapes such as
    `\(` and `\_` removed. The matched URL is kept as the record's PortalLink.

    Plan-rule links can carry a ConditionalAccessPolicyRule:<rule-id> title. For those links the rule ID
    identifies the affected object while the unchanged plan URL remains its PortalLink.

    Links with an empty target whose text is a user principal name (`[user@contoso.com]()`, as the
    Entra recommendation checks write them) are captured as users keyed by that UPN.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        # Markdown content of a test result to scan for entity deep links.
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [AllowEmptyString()]
        [string] $Markdown,

        # Optional test id to stamp on each extracted record for attribution.
        [Parameter(Mandatory = $false)]
        [string] $TestId
    )

    process {
        $guid = '[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}'

        # Ordered: more specific patterns first. Id = first capture group.
        $patterns = @(
            @{ System = 'EntraID'; Type = 'ConditionalAccessPolicyPlan'; Regex = "Microsoft_AAD_ConditionalAccess/PolicyPlanView\.ReactView/planId/($guid)" }
            @{ System   = 'EntraID'; Type = 'ConditionalAccessPolicy'; Regex = "Microsoft_AAD_ConditionalAccess/PolicyBlade/policyId/($guid)" }
            # The appId suffix is optional: some checks link the enterprise app by object id only.
            @{ System = 'EntraID'; Type = 'ServicePrincipal'; Regex = "ManagedAppMenuBlade/~/\w+/objectId/($guid)(?:/appId/$guid)?" }
            @{ System = 'EntraID'; Type = 'AppRegistration'; Regex = "ApplicationMenuBlade/~/\w+/appId/($guid)" }
            @{ System = 'EntraID'; Type = 'User'; Regex = "UserProfileMenuBlade/~/\w+/userId/($guid)" }
            @{ System = 'EntraID'; Type = 'Group'; Regex = "GroupDetailsMenuBlade/~/\w+/groupId/($guid)" }
            @{ System = 'EntraID'; Type = 'Device'; Regex = "DeviceDetailsMenuBlade/~/\w+/objectId/($guid)" }
            @{ System = 'EntraID'; Type = 'AgentIdentity'; Regex = "AgentIdentity\.MenuView/~/\w+/objectId/($guid)" }
            # By appId the link opens the blueprint (an application); by objectId, its service principal.
            @{ System = 'EntraID'; Type = 'AgentIdentityBlueprint'; Regex = "AgentBlueprintDetails\.MenuView/~/\w+/appId/($guid)" }
            @{ System = 'EntraID'; Type = 'AgentIdentityBlueprintPrincipal'; Regex = "AgentBlueprintDetails\.MenuView/~/\w+/objectId/($guid)" }
            @{ System = 'Intune'; Type = 'ConfigurationPolicy'; Regex = "Microsoft_Intune_Workflows/PolicySummaryBlade/policyId/($guid)" }
            @{ System = 'EntraID'; Type = 'AccessPackageCatalog'; Regex = "Microsoft_Azure_ELMAdmin/CatalogBlade/catalogId/($guid)" }
            @{ System = 'EntraID'; Type = 'AccessPackageCatalogDrift'; Regex = "ReconReviewAccessDriftBlade\.ReactView/(?:[^/]+/[^/]+/)*?catalogIdentifier/($guid)" }
            @{ System = 'EntraID'; Type = 'AccessPackage'; Regex = "EntitlementMenuBlade/~/overview/entitlementId/($guid)" }
            @{ System = 'EntraID'; Type = 'PimAlert'; Regex = "Microsoft_Azure_PIMCommon/AlertDetail/providerId/aadroles/alertId/([^/)\s]+)" }
            @{ System = 'EntraID'; Type = 'EntraRecommendation'; Regex = "RecommendationDetails\.ReactView/recommendationId/([^/)\s]+)" }
            @{ System = 'DefenderXDR'; Type = 'Device'; Regex = "security\.microsoft\.com/machines/v2/([^/?)\s]+)" }
            @{ System = 'ExchangeOnline'; Type = 'TransportRule'; Regex = "transportrules/:/ruleDetails/($guid)" }
            @{ System = 'ExchangeOnline'; Type = 'SharingPolicy'; Regex = "individualsharing/:/individualsharingdetails/([^/)\s]+)" }
        )

        $records = [System.Collections.Generic.List[object]]::new()
        if ([string]::IsNullOrWhiteSpace($Markdown)) { return @() }

        # Enumerate the links once and test each url against the table, rather than scanning the
        # whole markdown per pattern: the url is then available as the PortalLink, and the display
        # name comes from the link that owns it instead of a second search that can pick a
        # different occurrence. .NET allows the repeated 'url' group name across the alternation.
        # https only: display names are not escaped in result markdown, so a crafted name can smuggle
        # a javascript: url into a link that would otherwise match a portal pattern.
        # Consume backslash escapes before interpreting brackets. Generated names can contain escaped
        # unmatched or nested brackets; legacy unescaped names may contain one bracketed group.
        # The url may be followed by a link title (`[name](url "title")`).
        $linkPattern = '\[(?<name>(?:\\.|[^\[\]\\]|\[(?:\\.|[^\[\]\\])*\])+)\]\((?<url>https://[^)\s]+)(?:\s+"(?<title>[^"]*)")?\)|(?<url>https://[^\s)\]]+)'
        # Markdown backslash escapes (\( \_ \* ...) that result markdown adds around display names.
        # Must stay a superset of what Get-MtSafeMarkdown escapes, or a name keeps a literal
        # backslash on the affected-objects page. `:` and `@` were added there for GFM autolink
        # literals; `~` has been escaped by the helper for longer and was missing here too.
        # `&` is escaped when it starts an HTML entity (`&copy;`), so `Ops \&copy;` is read back
        # as `Ops &copy;`.
        $markdownEscape = '\\([\\`*_{}\[\]()#+\-.!|<>~:@&])'

        foreach ($link in [regex]::Matches($Markdown, $linkPattern)) {
            $url = $link.Groups['url'].Value
            if ([string]::IsNullOrEmpty($url)) { continue }

            foreach ($pattern in $patterns) {
                $match = [regex]::Match($url, $pattern.Regex)
                if (-not $match.Success) { continue }

                $displayName = $null
                if ($link.Groups['name'].Success) {
                    $displayName = $link.Groups['name'].Value -replace $markdownEscape, '$1'
                }

                $type = $pattern.Type
                $id = $match.Groups[1].Value
                if ($type -eq 'ConditionalAccessPolicyPlan' -and
                    $link.Groups['title'].Value -match "^ConditionalAccessPolicyRule:($guid)$") {
                    $type = 'ConditionalAccessPolicyRule'
                    $id = $Matches[1]
                }

                $records.Add([PSCustomObject]@{
                        System      = $pattern.System
                        AnchorKind  = 'Instance'
                        Type        = $type
                        Id          = $id
                        DisplayName = $displayName
                        PortalLink  = $url
                        TestId      = $TestId
                        Source      = 'Markdown'
                    })
                # Patterns are ordered most specific first, so the first hit owns the url.
                break
            }
        }

        # Users listed as empty links ([user@contoso.com]()) carry no portal link but name the user.
        foreach ($link in [regex]::Matches($Markdown, '\[(?<upn>[^\[\]\s()]+@[^\[\]\s()]+\.[^\[\]\s()]+)\]\(\)')) {
            $userPrincipalName = $link.Groups['upn'].Value -replace $markdownEscape, '$1'
            $records.Add([PSCustomObject]@{
                    System            = 'EntraID'
                    AnchorKind        = 'Instance'
                    Type              = 'User'
                    Id                = $userPrincipalName
                    DisplayName       = $userPrincipalName
                    UserPrincipalName = $userPrincipalName
                    PortalLink        = $null
                    TestId            = $TestId
                    Source            = 'Markdown'
                })
        }

        # Dedupe within this markdown blob: a check commonly links the same object from several rows.
        $deduped = $records | Group-Object -Property { "$($_.System)|$($_.Type)|$($_.Id)" } | ForEach-Object { $_.Group[0] }
        return @($deduped)
    }
}
