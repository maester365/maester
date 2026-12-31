function Invoke-MtServiceTransport {
    <#
    .SYNOPSIS
    Runs one Exchange Online or Security & Compliance cmdlet through the admin REST API and returns the raw
    JSON of each page.

    .DESCRIPTION
    The single place Maester sends these requests, so record and replay, request events and throttling
    live here. Posts the cmdlet to {host}/adminapi/beta/{tenantId}/InvokeCommand, the endpoint the
    ExchangeOnlineManagement module uses, and follows @odata.nextLink until the last page. A 429, 503 or 504
    is retried up to three times, waiting for Retry-After when the service sends it. So is a read (Get- or Test-)
    whose answer arrives broken: cut off, or with a body that cannot be decompressed.

    Returns one string per page, exactly as the service sent it.
    #>
    [CmdletBinding()]
    [OutputType([string[]], [object[]])]
    param(
        # The connection kept by Set-MtServiceToken.
        [Parameter(Mandatory)]
        [object] $Connection,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z]+-[A-Za-z0-9]+$')]
        [string] $Command,

        [Parameter()]
        [hashtable] $Parameters = @{}
    )

    $token = ConvertFrom-SecureString -SecureString $Connection.AccessToken -AsPlainText
    $baseUri = [uri]$Connection.BaseUri
    $authority = $baseUri.GetLeftPart([System.UriPartial]::Authority)
    if ($Connection.Service -eq 'Teams') {
        # Teams: one GET per configuration type, which returns every policy of that type. A restore also writes, as the
        # module does: New- posts to the type, Set- patches one policy and Remove- deletes it, named by its bare name
        # (Tag:Sales is sent as Sales).
        $verb, $noun = $Command -split '-', 2
        $configurationType = Get-MtTeamsConfigurationType -Command "Get-$noun"
        if (-not $configurationType -or $verb -notin 'Get', 'Set', 'New', 'Remove') { throw "$Command has no REST form that Maester knows." }
        $method = 'Get'
        $body = $null
        $eventService = 'Teams'
        $headers = @{ Authorization = "Bearer $token"; Accept = 'application/json' }
        $uri = '{0}/Skype.Policy/configurations/{1}' -f $authority, $configurationType
        if ($verb -ne 'Get') {
            $writeBody = @{}
            foreach ($k in $Parameters.Keys) { $writeBody[$k] = $Parameters[$k] }
            $bare = ([string]$writeBody['Identity']) -replace '^Tag:', ''
            if ([string]::IsNullOrWhiteSpace($bare)) { throw "$Command needs -Identity." }
            $writeBody['Identity'] = $bare
            switch ($verb) {
                'New' { $method = 'Post' }
                'Set' { $method = 'Patch'; $uri += '/configuration/' + [uri]::EscapeDataString($bare) }
                'Remove' { $method = 'Delete'; $uri += '/configuration/' + [uri]::EscapeDataString($bare); $writeBody = @{} }
            }
            $body = $writeBody | ConvertTo-Json -Depth 20 -Compress
        }
    } elseif ($Connection.Service -eq 'SharePointOnline') {
        # A restore also writes: Set-PnPTenant and Set-SPOTenant patch the object their Get- reads, and a tenant theme is
        # added, updated and deleted with the theme manager, and a site design with the site script utility, as PnP.PowerShell does.
        $verb, $noun = $Command -split '-', 2
        $method = 'Get'
        $body = $null
        $spoConvert = $null
        if ($noun -in 'PnPTenantTheme', 'SPOTheme' -and $verb -in 'New', 'Set', 'Remove') {
            $themeName = [string]$Parameters['Name']
            if ([string]::IsNullOrWhiteSpace($themeName)) { throw "$Command needs -Name." }
            $method = 'Post'
            $action = @{ New = 'AddTenantTheme'; Set = 'UpdateTenantTheme'; Remove = 'DeleteTenantTheme' }[$verb]
            $path = "_api/thememanager/$action"
            $writeBody = @{ name = $themeName }
            if ($verb -ne 'Remove') {
                $writeBody['themeJson'] = (@{ palette = $Parameters['Palette']; isInverted = [bool]$Parameters['IsInverted'] } | ConvertTo-Json -Depth 10 -Compress)
            }
            $body = $writeBody | ConvertTo-Json -Depth 10 -Compress
        } elseif ($noun -in 'PnPSiteDesign', 'SPOSiteDesign' -and $verb -in 'New', 'Set', 'Remove') {
            # Site designs: CreateSiteDesign, UpdateSiteDesign and DeleteSiteDesign of the site script utility, by Id.
            $method = 'Post'
            $utility = '_api/Microsoft.SharePoint.Utilities.WebTemplateExtensions.SiteScriptUtility'
            $designId = [string]$Parameters['Id']
            if ($verb -ne 'New' -and [string]::IsNullOrWhiteSpace($designId)) { throw "$Command needs -Id." }
            $info = [ordered]@{}
            foreach ($k in $Parameters.Keys) { if ($k -ne 'Id') { $info[$k] = $Parameters[$k] } }
            switch ($verb) {
                'New' { $path = "$utility.CreateSiteDesign"; $body = @{ info = $info } | ConvertTo-Json -Depth 20 -Compress }
                'Set' { $info['Id'] = $designId; $path = "$utility.UpdateSiteDesign"; $body = @{ updateInfo = $info } | ConvertTo-Json -Depth 20 -Compress }
                'Remove' { $path = "$utility.DeleteSiteDesign"; $body = @{ id = $designId } | ConvertTo-Json -Compress }
            }
        } elseif ($verb -eq 'Set' -and $noun -in 'PnPTenant', 'SPOTenant') {
            $method = 'Patch'
            $writeBody = @{}
            foreach ($k in $Parameters.Keys) { $writeBody[$k] = $Parameters[$k] }
            $body = $writeBody | ConvertTo-Json -Depth 20 -Compress
            $path = Get-MtSpoRestPath -Command "Get-$noun"
        } elseif ($verb -eq 'Get') {
            $path = Get-MtSpoRestPath -Command $Command
        } else {
            $path = $null
        }
        if (-not $path) { throw "$Command has no REST form that Maester knows." }
        if ($path -like 'POST *') {
            $method = 'Post'
            $path = $path.Substring(5)
            $body = '{}'
        }
        if ($verb -eq 'Get' -and $noun -in 'PnPTenantTheme', 'SPOTheme') {
            # The theme manager lists themes as themePreviews, each with its theme as JSON text (null when there are
            # none): rows as PnP.PowerShell returns them, Name, Palette and IsInverted.
            $spoConvert = {
                param([string] $Text)
                $rows = [System.Collections.Generic.List[object]]::new()
                $answer = $Text | ConvertFrom-Json -AsHashtable -Depth 20
                foreach ($preview in @($answer['themePreviews'] | Where-Object { $_ })) {
                    $theme = if ($preview['themeJson']) { [string]$preview['themeJson'] | ConvertFrom-Json -AsHashtable -Depth 20 } else { @{} }
                    $rows.Add([ordered]@{ Name = [string]$preview['name']; Palette = $theme['palette']; IsInverted = [bool]$theme['isInverted'] })
                }
                ConvertTo-Json -InputObject @{ value = $rows.ToArray() } -Depth 20 -Compress
            }
        }
        $eventService = 'SharePoint'
        $headers = @{ Authorization = "Bearer $token"; Accept = 'application/json;odata=nometadata' }
        $uri = '{0}/{1}' -f $authority, $path
    } else {
        $method = 'Post'
        $body = @{ CmdletInput = @{ CmdletName = $Command; Parameters = $Parameters } } |
            ConvertTo-Json -Depth 10 -Compress
        $eventService = 'Exchange'
        $headers = @{
            Authorization      = "Bearer $token"
            'X-AnchorMailbox'  = "UPN:SystemMailbox{bb558c35-97f1-4cb9-8ff7-d53741dc928c}@$($Connection.Organization)"
            'X-ResponseFormat' = 'json'
            Accept             = 'application/json; odata.metadata=minimal'
        }
        if ($Connection.PSObject.Properties['ResolveRegion'] -and $Connection.ResolveRegion) {
            Resolve-MtComplianceEndpoint -Connection $Connection -Headers $headers -Body $body
        }
        $baseUri = [uri]$Connection.BaseUri
        $authority = $baseUri.GetLeftPart([System.UriPartial]::Authority)
        $uri = '{0}/adminapi/beta/{1}/InvokeCommand' -f $authority, [uri]::EscapeDataString($Connection.TenantId)
    }
    # Never follow a redirect: PowerShell would follow it to whatever host and port it names. The timeout
    # covers the whole request, and some reads (DLP policies in a large tenant) take minutes to answer.
    $request = @{
        Method = $method; Headers = $headers; SkipHttpErrorCheck = $true; ErrorAction = 'Stop'
        MaximumRedirection = 0; TimeoutSec = 600
    }
    if ($body) { $request['Body'] = $body; $request['ContentType'] = 'application/json' }

    $pages = [System.Collections.Generic.List[string]]::new()
    $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
    $answered = $false
    $status = 0
    try {
        while ($uri) {
            $attempt = 0
            while ($true) {
                $attempt++
                try {
                    $response = Invoke-WebRequest -Uri $uri @request
                } catch {
                    # A broken answer to a read is asked for again. Not a change, which the service may have made, and not
                    # a host that cannot be reached or a timeout, where another try only makes the run wait longer.
                    $broken = $false
                    for ($cause = $_.Exception; $cause; $cause = $cause.InnerException) {
                        if ($cause -is [System.OperationCanceledException] -or $cause -is [System.TimeoutException]) { $broken = $false; break }
                        if ($cause -is [System.IO.InvalidDataException] -or $cause -is [System.IO.IOException]) { $broken = $true }
                    }
                    if ($broken -and $attempt -lt 4 -and $Command -match '^(Get|Test)-') {
                        $wait = [math]::Pow(2, $attempt)
                        Write-Verbose "$Command`: the answer arrived broken ($($_.Exception.GetBaseException().Message)), retrying in $wait s."
                        Start-Sleep -Seconds $wait
                        continue
                    }
                    # A new error with the message only: Invoke-WebRequest's error keeps the request, with the
                    # Authorization header, as its target, and the results file would keep the token.
                    $reason = $_.Exception.GetBaseException().Message
                    if ($reason -match 'redirect') { $reason = 'the service redirected the request, and Maester does not follow redirects' }
                    throw [System.Net.Http.HttpRequestException]::new("$Command`: the request to $(([uri]$uri).Host) failed: $reason")
                }
                if ([int]$response.StatusCode -in 301, 302, 303, 307, 308) {
                    throw [System.Net.Http.HttpRequestException]::new("$Command`: $(([uri]$uri).Host) redirected the request, and Maester does not follow redirects.")
                }
                $status = [int]$response.StatusCode
                if ($status -in 429, 503, 504 -and $attempt -lt 4) {
                    $wait = 0
                    $retryAfter = @($response.Headers['Retry-After'])[0]
                    if (-not [int]::TryParse([string]$retryAfter, [ref]$wait)) { $wait = [math]::Pow(2, $attempt) }
                    $wait = [math]::Min([math]::Max($wait, 1), 60)
                    Write-Verbose "$Command`: the service answered $status, retrying in $wait s."
                    Start-Sleep -Seconds $wait
                    continue
                }
                break
            }

            $content = [string]$response.Content
            if ($status -lt 200 -or $status -ge 300) {
                throw (New-MtServiceError -Command $Command -StatusCode $status -Content $content)
            }
            if ($Command -notlike 'Get-*' -and [string]::IsNullOrWhiteSpace($content)) {
                # A Teams or SharePoint write, which the service answers with no body (201 or 204). A read with no body still fails.
                $pages.Add('')
                $uri = $null
                continue
            }
            if ($Connection.Service -eq 'SharePointOnline' -and $spoConvert) { $content = & $spoConvert $content }
            $pages.Add($content)

            # Only the top-level @odata.nextLink matters, however deep the rows are. Teams answers with a bare
            # array, which has no next page. A page that is not JSON fails the read rather than end it early.
            $next = $null
            try {
                $document = [System.Text.Json.JsonDocument]::Parse($content)
            } catch {
                throw [System.Net.Http.HttpRequestException]::new("$Command`: the service answered with a page that is not JSON.")
            }
            try {
                $nextProperty = [System.Text.Json.JsonElement]::new()
                if ($document.RootElement.ValueKind -eq [System.Text.Json.JsonValueKind]::Object -and
                    $document.RootElement.TryGetProperty('@odata.nextLink', [ref]$nextProperty) -and
                    $nextProperty.ValueKind -eq [System.Text.Json.JsonValueKind]::String) {
                    $next = $nextProperty.GetString()
                }
            } finally { $document.Dispose() }
            if ($next) {
                $nextUri = [uri]$next
                # Never send the token to another host than the one the connection names.
                if (-not $nextUri.IsAbsoluteUri -or $nextUri.Scheme -ne 'https' -or
                    -not [string]::Equals($nextUri.Host, $baseUri.Host, [System.StringComparison]::OrdinalIgnoreCase)) {
                    throw "$Command`: the service returned a next page on another host ($($nextUri.Host)); Maester did not follow it."
                }
                $uri = $nextUri.AbsoluteUri
            } else {
                $uri = $null
            }
        }
        $answered = $true
    } finally {
        if ($requestClock) {
            Send-MtRunRequestEvent -Service $eventService -Method $method.ToUpperInvariant() -Path $Command -Status $status -Failed:(-not $answered) -Clock $requestClock
        }
    }
    return , $pages.ToArray()
}
