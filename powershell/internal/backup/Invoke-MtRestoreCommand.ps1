function Invoke-MtRestoreCommand {
    <#
    .SYNOPSIS
    Internal: Runs one Exchange Online or Security & Compliance cmdlet for a restore and returns its status and body,
    never throwing for a service error.

    .DESCRIPTION
    A restore recipe of kind cmdlet writes with cmdlets (Set-, New-) and reads back with its Get- cmdlet. Each run goes
    straight to the admin REST API (Invoke-MtServiceTransport), never through the session cache, because a restore
    must see the tenant as it is now. Under Graph emulation (Enable-MtGraphFixture -Mode Emulate) the emulated tenant
    answers instead, at CMDLET /<endpoint>/<command>.

    Returns an MtRestoreResponse: 200 with the rows as the service sent them, {"value":[...]}, for a read or a New-, 204 for a change, and the
    service's status with an error body ({"error":{"code","message"}}) when the cmdlet fails; an object that does not
    exist is 404.

    .EXAMPLE
    Invoke-MtRestoreCommand -Endpoint exchange -Command Set-HostedContentFilterPolicy -Parameters '{"Identity":"Default","BulkThreshold":6}'

    Changes the default anti-spam policy and returns 204.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # exchange or compliance.
        [Parameter(Mandatory)]
        [ValidateSet('exchange', 'compliance', 'teams', 'sharepoint')]
        [string] $Endpoint,

        # The cmdlet, such as Set-HostedContentFilterPolicy.
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z]+-[A-Za-z0-9]+$')]
        [string] $Command,

        # The parameters as a JSON object, or nothing.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Parameters
    )

    $response = [Maester.Engine.Backup.Restore.MtRestoreResponse]::new()
    $state = $__MtSession.GraphFixture
    if ($state -and $state.Mode -eq 'Emulate') {
        $answer = $state.Emulator.Handle('CMDLET', "/$Endpoint/$Command", $Parameters)
        $state.Served++
        if ($answer.Unrouted) {
            throw "The emulated tenant has no cmdlet type for $Command ($Endpoint). Seed its type in the scenario's live.json."
        }
        $response.Status = [int]$answer.Status
        $response.Body = $answer.Body
        return $response
    }

    $service = switch ($Endpoint) { 'exchange' { 'ExchangeOnline' } 'teams' { 'Teams' } 'sharepoint' { 'SharePointOnline' } default { 'SecurityCompliance' } }
    $connection = Get-MtServiceConnection -Service $service
    if (-not $connection) {
        $response.Status = 401
        $response.Body = (@{ error = @{ code = 'NotConnected'; message = "Maester has no REST connection to $service. Run Connect-Maester -UseRest or Set-MtServiceToken -Service $service first." } } | ConvertTo-Json -Compress)
        return $response
    }
    $table = @{}
    if (-not [string]::IsNullOrWhiteSpace($Parameters)) {
        $parsed = $Parameters | ConvertFrom-Json -AsHashtable -Depth 50
        foreach ($key in $parsed.Keys) { $table[$key] = $parsed[$key] }
    }
    try {
        # The transport returns its pages as one array: flatten it to the page strings.
        $pages = @(Invoke-MtServiceTransport -Connection $connection -Command $Command -Parameters $table | ForEach-Object { $_ })
        if ($Command -like 'Get-*' -or $Command -like 'New-*') {
            # The rows of every page, as the service sent them: the caller converts them as a backup does.
            $rows = [System.Text.Json.Nodes.JsonArray]::new()
            foreach ($page in $pages) {
                if ([string]::IsNullOrWhiteSpace($page)) { continue }
                $document = [System.Text.Json.Nodes.JsonNode]::Parse($page)
                # Assigned directly, never from an if expression, which would unroll the array.
                $list = $null
                if ($document -is [System.Text.Json.Nodes.JsonObject] -and $document.ContainsKey('value')) { $list = $document['value'] }
                # Teams answers with a bare array of every policy of the type.
                if ($document -is [System.Text.Json.Nodes.JsonArray]) { $list = $document }
                # SharePoint answers a tenant read with the object itself.
                if ($Endpoint -eq 'sharepoint' -and $document -is [System.Text.Json.Nodes.JsonObject] -and -not $document.ContainsKey('value')) {
                    $list = [System.Text.Json.Nodes.JsonArray]::new()
                    $list.Add([System.Text.Json.Nodes.JsonNode]::Parse($page))
                }
                if ($list -is [System.Text.Json.Nodes.JsonArray]) {
                    for ($i = 0; $i -lt $list.Count; $i++) { $rows.Add([System.Text.Json.Nodes.JsonNode]::Parse($list[$i].ToJsonString())) }
                }
            }
            if ($Endpoint -in 'teams', 'sharepoint' -and $Command -like 'Get-*' -and $table['Identity']) {
                # Teams and SharePoint read every object of the type: keep the one asked for (a Teams policy as Tag:Sales or
                # Sales, a SharePoint theme by its Name and a site design by its Id), or say 404.
                $wanted = if ($Endpoint -eq 'teams') { ([string]$table['Identity']) -replace '^Tag:', '' } else { [string]$table['Identity'] }
                $idProperty = if ($Endpoint -eq 'teams') { 'Identity' } else { 'Name' }
                $kept = [System.Text.Json.Nodes.JsonArray]::new()
                for ($i = 0; $i -lt $rows.Count; $i++) {
                    # A SharePoint site design is named by its Id, a theme by its Name.
                    $id = if ($Endpoint -eq 'sharepoint' -and $null -ne $rows[$i]['Id']) { [string]$rows[$i]['Id'] } else { [string]$rows[$i][$idProperty] }
                    if ($Endpoint -eq 'teams') { $id = $id -replace '^Tag:', '' }
                    if ($id -eq $wanted) { $kept.Add([System.Text.Json.Nodes.JsonNode]::Parse($rows[$i].ToJsonString())) }
                }
                if ($kept.Count -eq 0) {
                    $response.Status = 404
                    $response.Body = (@{ error = @{ code = 'NotFound'; message = "The $Command policy $($table['Identity']) couldn't be found." } } | ConvertTo-Json -Compress)
                    return $response
                }
                $rows = $kept
            }
            $body = [System.Text.Json.Nodes.JsonObject]::new()
            $body.Add('value', $rows)
            $response.Status = 200
            $response.Body = $body.ToJsonString()
        } else {
            $response.Status = 204
        }
    } catch {
        $exception = $_.Exception
        $status = if ($exception.Data.Contains('StatusCode')) { [int]$exception.Data['StatusCode'] } else { 0 }
        $typeName = if ($exception.Data.Contains('RemoteException')) { [string]$exception.Data['RemoteException'].TypeName } else { '' }
        $code = if ($typeName) { ($typeName -split '\.')[-1] } elseif ($exception.Data.Contains('ErrorCode')) { [string]$exception.Data['ErrorCode'] } else { 'ServiceError' }
        # The admin API answers a missing object with an error, not a 404: say 404, as a Graph read would.
        if ($code -eq 'ManagementObjectNotFoundException' -or $exception.Message -match "couldn't be found") { $status = 404 }
        if ($status -lt 400) { $status = 400 }
        $response.Status = $status
        $response.Body = (@{ error = @{ code = $code; message = $exception.Message } } | ConvertTo-Json -Compress)
    }
    return $response
}
