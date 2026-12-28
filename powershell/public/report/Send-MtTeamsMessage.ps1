function Send-MtTeamsMessage {
    <#
    .SYNOPSIS
    Send an adaptive card in a teams channel with the summary of the Maester test results

    .DESCRIPTION
    Uses Graph API to send an adaptive card in a teams channel with the summary of the Maester test results.

    The Graph API parameter set requires the delegated ChannelMessage.Send permission in Microsoft Graph and sends
    the message on behalf of a signed-in work or school account.

    Teamwork.Migrate.All is an application permission for importing messages during a migration. It is not supported
    for sending routine Teams alerts. Use the webhook parameter set in non-interactive environments such as Azure
    DevOps and GitHub Actions.

    When running interactively this can be done by running the following command:

    ```
    Connect-MtGraph -SendTeamsMessage
    ```

    .EXAMPLE
    Send-MtTeamsMessage -MaesterResults $MaesterResults -TeamId '00000000-0000-0000-0000-000000000000' -TeamChannelId '19%3A00000000000000000000000000000000%40thread.tacv2' -Subject 'Maester Results' -TestResultsUri "https://github.com/contoso/maester/runs/123456789"

    Sends an Adaptive Card in a Teams Channel with the summary of the Maester test results to the specified channel along with the link to the detailed test results.

    .EXAMPLE
    Send-MtTeamsMessage -MaesterResults $MaesterResults -TeamChannelWebhookUri 'https://some-url.logic.azure.com/workflows/invoke?api-version=2016-06-01' -Subject 'Maester Results' -TestResultsUri "https://github.com/contoso/maester/runs/123456789"

    Sends an Adaptive Card in a Teams Channel with the summary of the Maester test results to the specified channel along with the link to the detailed test results.


    .LINK
    https://maester.dev/docs/commands/Send-MtTeamsMessage
    #>
    [CmdletBinding()]
    param(
        # The Maester test results returned from `Invoke-Pester -PassThru | ConvertTo-MtMaesterResult`
        # Import-MtMaesterResult must return one result. Combine multiple results with Merge-MtMaesterResult first.
        [Parameter(Mandatory = $true, Position = 0)]
        [psobject] $MaesterResults,

        # The Teams team where the test results should be posted.
        # To get the TeamId, right-click on the channel in Teams and select 'Get link to channel'. Use the value of groupId. e.g. ?groupId=<TeamId>
        [Parameter(Mandatory = $true, Position = 1, ParameterSetName = "MSGraph")]
        [string] $TeamId,

        # The channel where the message should be posted. e.g. 19%3A00000000000000000000000000000000%40thread.tacv2
        # To get the TeamChannelId, right-click on the channel in Teams and select 'Get link to channel'. Use the value found between channel and the channel name. e.g. /channel/<TeamChannelId>/my%20channel
        [Parameter(Mandatory = $true, Position = 2, ParameterSetName = "MSGraph")]
        [string] $TeamChannelId,

        # The URL of the webhook where the message should be posted. e.g. 'https://some-url.logic.azure.com/workflows/invoke?api-version=2016-06-01'
        # To get the webhook Url, right-click on the channel in Teams and select 'Workflow'. Create a workflow using the 'Post to a channel when a webhook request is received' template. Use the value after complete
        [Parameter(Mandatory = $true, Position = 1, ParameterSetName = "Webhook")]
        [string] $TeamChannelWebhookUri,

        # The subject of the card. Defaults to 'Maester Test Results'.
        [string] $Subject,

        # Uri to the detailed test results page.
        [string] $TestResultsUri

    )

    <#
        # Developer guide for editing the Adaptive Card.
        - Authoring of the Adaptive Card is done using the Adaptive Card Designer.
        - Card Payload can be found in /powershell/assets/AdaptiveCardPayloadTemplate.json
        - Open https://adaptivecards.io/designer/, insert the payload and example data ($adaptiveCardData | ConvertTo-Json -depth 5)
        - Make changes as needed
        - Copy the payload and paste it into the /powershell/assets/AdaptiveCardPayloadTemplate.json file in the assets folder

        To do:
        - Add a switch to send the card to a user instead of a channel
    #>
    $MaesterResults = Resolve-MtReportResult -Result $MaesterResults

    if (!$TeamChannelWebhookUri) {
        if (!(Test-MtContext -SendTeamsMessage)) { return }
    } else {
        # Check if TeamChannelWebhookUri is a valid URL
        $urlPattern = '^(https)://[^\s/$.?#].[^\s]*$'
        if (-not ($TeamChannelWebhookUri -match $urlPattern)) {
            Write-Output "Invalid Webhook URL: $TeamChannelWebhookUri"
            return
        }
    }

    if (!$Subject) { $Subject = "Maester Test Results" }

    $adaptiveCardTemplateFilePath = Join-Path -Path $PSScriptRoot -ChildPath '../../assets/AdaptiveCardPayloadTemplate.json'
    $adaptiveCardTemplate = Get-Content -Path $adaptiveCardTemplateFilePath -Raw

    $CurrentVersion = $MaesterResults.CurrentVersion
    $LatestVersion = $MaesterResults.LatestVersion
    $ModuleVersion =
    if ($currentVersion -ne $latestVersion) {
        "$currentVersion → Latest version: $latestVersion"
    } else {
        "$currentVersion"
    }

    $NotRunCount = $MaesterResults.NotRunCount
    if ([string]::IsNullOrEmpty($MaesterResults.NotRunCount)) { $NotRunCount = "-" }
    $skippedCount = $MaesterResults.SkippedCount
    if ([string]::IsNullOrEmpty($MaesterResults.SkippedCount)) { $skippedCount = "-" }
    $investigateCount = $MaesterResults.investigateCount
    if ([string]::IsNullOrEmpty($MaesterResults.investigateCount)) { $investigateCount = "-" }
    $adaptiveCardData = @{
        title       = $Subject
        description = "Results for Maester Test run of $($MaesterResults.ExecutedAt)"
        run         = @{
            TenantName       = $MaesterResults.TenantName
            TenantId         = $MaesterResults.TenantId
            ModuleVersion    = $ModuleVersion
            TotalCount       = $MaesterResults.TotalCount
            PassedCount      = $MaesterResults.PassedCount
            FailedCount      = $MaesterResults.FailedCount
            InvestigateCount = $investigateCount
            SkippedCount     = $skippedCount
            NotRunCount      = $NotRunCount
            TestResultURL    = $TestResultsUri
        }
    }

    # if $adaptiveCardData.run.TestResultURL is not set, remove the TestResultURL property from the adaptive card json template
    if (!$TestResultsUri) {
        $adaptiveCardData.run.Remove("TestResultURL")
        # Remove button with link to full testresults from the adaptive card json template
        $adaptiveCardTemplate = $adaptiveCardTemplate | ConvertFrom-Json
        $adaptiveCardTemplate.body = $adaptiveCardTemplate.body | Where-Object type -ne 'ActionSet'
        $adaptiveCardTemplate = $adaptiveCardTemplate | ConvertTo-Json -Depth 10
    }

    # Identify and replace variables because 'Inline Data' is not supported by Microsoft Teams...
    # This regex matches placeholders like ${$root.run.TestResultURL} and ${$root.TenantName}
    $pattern = '\$\{\$root\.([a-zA-Z0-9_.]+)\}'

    $adaptiveCardBody = [regex]::Replace($adaptiveCardTemplate, $pattern, {
            param($match)
            # Extract the property path from the match, splitting by '.'
            $propertyPath = $match.Groups[1].Value.Split('.')
            # Navigate through the $adaptiveCardData based on the property path
            $currentValue = $adaptiveCardData
            foreach ($property in $propertyPath) {
                if ($currentValue -is [System.Collections.IDictionary] -and $currentValue.ContainsKey($property)) {
                    $currentValue = $currentValue[$property]
                } else {
                    # Debugging output to help identify where it fails
                    Write-Verbose "Failed to find property: $property in path: $($match.Groups[1].Value)"
                    # If the property does not exist, return the original placeholder
                    return $match.Value
                }
            }
            # Return the final value to replace the placeholder
            $currentValue
        })

    $passedCount = if ($null -ne $adaptiveCardData.run.PassedCount) { [int]$adaptiveCardData.run.PassedCount } else { 0 }
    $failedCount = if ($null -ne $adaptiveCardData.run.FailedCount) { [int]$adaptiveCardData.run.FailedCount } else { 0 }
    $investigateCount = if ($null -ne $adaptiveCardData.run.InvestigateCount -or $adaptiveCardData.run.InvestigateCount -ne '-') { [int]$adaptiveCardData.run.InvestigateCount } else { 0 }

    # Set donut values
    $adaptiveCardBody = $adaptiveCardBody.replace('99990', $passedCount.ToString())
    $adaptiveCardBody = $adaptiveCardBody.replace('99991', $failedCount.ToString())
    $adaptiveCardBody = $adaptiveCardBody.replace('99992', $investigateCount.ToString())

    if (!$TeamChannelWebhookUri) {
        $attachmentGuid = New-Guid

        $params = @{
            subject     = $null
            body        = @{
                contentType = "html"
                content     = "<attachment id=""$attachmentGuid""></attachment>"
            }
            attachments = @(
                @{
                    id           = "$attachmentGuid"
                    contentType  = "application/vnd.microsoft.card.adaptive"
                    contentUrl   = $null
                    content      = $adaptiveCardBody.toString()
                    name         = $null
                    thumbnailUrl = $null
                }
            )
        }

        $SendTeamsMessageUri = "/v1.0/teams/$($TeamId)/channels/$($TeamChannelId)/messages"
        Write-Verbose -Message "Uri: $SendTeamsMessageUri"

        Invoke-MgGraphRequest -Method POST -Uri $SendTeamsMessageUri -Body $params | Out-Null
    } else {
        $params = @{
            type        = "message"
            attachments = @(
                @{
                    contentType = "application/vnd.microsoft.card.adaptive"
                    contentUrl  = $null
                    content     = $null
                }
            )
        }

        $params.attachments[0].content = ($adaptiveCardBody | convertFrom-Json)
        Write-Verbose -Message "Posting message to Teams channel using webhook: $TeamChannelWebhookUri"
        Invoke-RestMethod -Method post -ContentType 'Application/Json' -Body ($params | ConvertTo-Json -Depth 25) -Uri $TeamChannelWebhookUri
    }
}
