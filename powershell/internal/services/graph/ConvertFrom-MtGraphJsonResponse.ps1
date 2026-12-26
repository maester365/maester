function ConvertFrom-MtGraphJsonResponse {
    <#
    .SYNOPSIS
    Internal: Splits the JSON text of a Graph response into the JSON text of each object, for Invoke-MtGraphRequest -OutputType Json.

    .DESCRIPTION
    Invoke-MtGraphRequest pages, batches and caches responses by reading their nextLink, value and batch responses.
    With -OutputType Json it must do all of that without parsing the objects into PowerShell objects, because
    ConvertFrom-Json turns text that looks like a date into a DateTime and loses how Graph wrote it. This function
    reads the structure with System.Text.Json and keeps every object as the exact text Graph sent (GetRawText).

    Returns, for:
    - a collection (a "value" array with nothing beside it but annotations such as @odata.nextLink, and an
      @odata.context that does not end in /$entity): an object with each annotation (its value as text, a number or
      a boolean) and "value", a string array with the JSON text of each item;
    - a batch (-Batch): an object with "responses", each with id (string), status (int), headers (an object) and body:
      for a status of 400 or more the error as an object (ConvertFrom-Json), otherwise the body converted as a
      response itself;
    - anything else, such as a single object (even one with a "value" property of its own): its JSON text.

    .EXAMPLE
    ConvertFrom-MtGraphJsonResponse -Json '{"value":[{"id":"1","when":"2026-01-01T00:00:00.1200000Z"}]}'

    Returns an object whose value is @('{"id":"1","when":"2026-01-01T00:00:00.1200000Z"}').
    #>
    [CmdletBinding()]
    [OutputType([object], [string])]
    param(
        # The response body as Graph sent it. An empty body returns $null.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Json,

        # The response is the answer to a $batch request.
        [Parameter()]
        [switch] $Batch
    )

    if ([string]::IsNullOrWhiteSpace($Json)) { return $null }

    # The value of an annotation (@odata.nextLink, @odata.count): text, a number or a boolean, as the paging loop reads it.
    $readAnnotation = {
        param([System.Text.Json.JsonElement] $Element)
        switch ($Element.ValueKind) {
            'String' { return $Element.GetString() }
            'Null' { return $null }
            default { return (ConvertFrom-Json -InputObject $Element.GetRawText()) }
        }
    }

    # A collection is a value array with only annotations beside it. Anything else is one object, kept whole.
    $readResponse = {
        param([System.Text.Json.JsonElement] $Element)
        $raw = $Element.GetRawText()
        if ($Element.ValueKind -ne 'Object') { return $raw }
        $valueElement = [System.Text.Json.JsonElement]::new()
        if (-not $Element.TryGetProperty('value', [ref] $valueElement) -or $valueElement.ValueKind -ne 'Array') { return $raw }
        $page = [ordered]@{}
        foreach ($property in $Element.EnumerateObject()) {
            if ($property.Name -eq 'value') { continue }
            # A property that is not an annotation means the value array belongs to an object, not a collection.
            if (-not $property.Name.StartsWith('@')) { return $raw }
            $page[$property.Name] = & $readAnnotation $property.Value
        }
        if ([string]$page['@odata.context'] -match '/\$entity$') { return $raw }
        $items = [System.Collections.Generic.List[string]]::new()
        foreach ($item in $valueElement.EnumerateArray()) { $items.Add($item.GetRawText()) }
        $page['value'] = [string[]]$items.ToArray()
        return [pscustomobject]$page
    }

    $document = [System.Text.Json.JsonDocument]::Parse($Json)
    try {
        $root = $document.RootElement
        if (-not $Batch) { return & $readResponse $root }

        $responses = [System.Collections.Generic.List[object]]::new()
        $responsesElement = [System.Text.Json.JsonElement]::new()
        if ($root.ValueKind -eq 'Object' -and $root.TryGetProperty('responses', [ref] $responsesElement) -and $responsesElement.ValueKind -eq 'Array') {
            foreach ($subResponse in $responsesElement.EnumerateArray()) {
                $id = $null; $status = 0; $headers = $null; $body = $null
                foreach ($property in $subResponse.EnumerateObject()) {
                    switch ($property.Name) {
                        'id' { $id = if ($property.Value.ValueKind -eq 'String') { $property.Value.GetString() } else { $property.Value.GetRawText() } }
                        'status' { $status = $property.Value.GetInt32() }
                        'headers' { $headers = ConvertFrom-Json -InputObject $property.Value.GetRawText() }
                        'body' { $body = $property.Value }
                    }
                }
                $bodyValue = $null
                if ($null -ne $body -and $body.ValueKind -ne 'Null') {
                    # A failed request's error is read by code and message, so it is an object. A body that answers the
                    # request keeps its objects as text, like the response to a single request.
                    $bodyValue = if ($status -ge 400) { ConvertFrom-Json -InputObject $body.GetRawText() } else { & $readResponse $body }
                }
                $responses.Add([pscustomobject]@{ id = $id; status = $status; headers = $headers; body = $bodyValue })
            }
        }
        return [pscustomobject]@{ responses = $responses.ToArray() }
    } finally {
        $document.Dispose()
    }
}
