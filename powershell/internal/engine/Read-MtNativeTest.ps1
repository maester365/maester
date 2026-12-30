function Read-MtNativeTest {
    <#
    .SYNOPSIS
    Reads a native test file (Test.<ID>.ps1) from its AST and validates its [MaesterTest] metadata.

    .DESCRIPTION
    The file is parsed, never executed (design section 3.2). Returns one object with the attribute
    properties, the test function's name, its parameters (name, type, default, allowed values, range,
    kind and description), the paired .md file and a list of Errors. An error has a Code from the
    closed list (InvalidMetadata, LoadFailed, RequiresNewerMaester), a Message and a Line.

    Rules: exactly one [MaesterTest] function per file; named arguments only; constant values only;
    at the top level only function definitions; the file name is Test.<Id>.ps1; parameters are int,
    bool, switch, string or string[] with constant defaults and none mandatory; [CmdletBinding()] is
    required.

    Product, RelatedProduct, Feature, Area and ResourceType are resolved through the taxonomy registry
    (test attribute design, section 2.2): a registry value is stored as its key, whatever its case, and a
    product alias as the product's key. A test shipped with Maester must use registry values, and a Feature
    of its Product; a custom test keeps any other value as written.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Path to a Test.<ID>.ps1 file.
        [Parameter(Mandatory)]
        [string] $Path,

        # The test ships with Maester: the BuiltIn-required properties must be present and services must be registered.
        [Parameter()]
        [switch] $BuiltIn
    )

    $schema = Get-MtTestSchema
    $registry = Get-MtServiceRegistry
    $errors = [System.Collections.Generic.List[pscustomobject]]::new()
    $file = (Resolve-Path -LiteralPath $Path).Path
    $test = [ordered]@{
        File                 = $file
        FunctionName         = $null
        Line                 = 1
        Id                   = $null
        Title                = $null
        Product              = $null
        RelatedProduct       = @()
        Feature              = $null
        Area                 = $null
        ResourceType         = $null
        Severity             = $null
        UserImpact           = $null
        ImplementationCost   = $null
        Mitre                = @()
        Control              = @()
        Service              = @()
        License              = @()
        Permission           = @()
        TenantType           = @()
        Cloud                = @()
        Platform             = @()
        Lifecycle            = 'Stable'
        ReplacedBy           = $null
        LongRunning          = $false
        Exclusive            = $false
        InstanceSource       = $null
        Tag                  = @()
        Author               = @()
        Contributor          = @()
        HelpUrl              = $null
        Parameters           = @()
        UnregisteredServices = @()
        MarkdownPath         = $null
        RequiresMaester      = $null
        ShimCommand          = $null
        BuiltIn              = $BuiltIn.IsPresent
        Errors               = $errors
    }
    $addError = { param($code, $message, $line) $errors.Add([pscustomobject]@{ Code = $code; Message = $message; Line = $line }) }

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$parseErrors)

    # The ID is still worth knowing when the file does not parse, so its row can name it.
    $fileId = ([System.IO.Path]::GetFileName($file) -replace '^Test\.', '' -replace '\.ps1$', '')
    if ($parseErrors) {
        $test.Id = $fileId
        foreach ($e in ($parseErrors | Select-Object -First 3)) { & $addError 'LoadFailed' "The file does not parse: $($e.Message)" $e.Extent.StartLineNumber }
        return [pscustomobject]$test
    }

    # #Requires -Modules Maester -Version x.y
    if ($ast.ScriptRequirements) {
        $requiresMaester = $ast.ScriptRequirements.RequiredModules | Where-Object { $_.Name -eq 'Maester' } | Select-Object -First 1
        if ($requiresMaester) {
            $test.RequiresMaester = if ($requiresMaester.RequiredVersion) { $requiresMaester.RequiredVersion } elseif ($requiresMaester.Version) { $requiresMaester.Version } else { $null }
        }
    }

    # Top level: function definitions only.
    foreach ($statement in $ast.EndBlock.Statements) {
        if ($statement -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) {
            & $addError 'InvalidMetadata' "A test file may contain only function definitions at the top level; found '$($statement.Extent.Text.Split("`n")[0].Trim())'." $statement.Extent.StartLineNumber
        }
    }
    foreach ($block in @($ast.BeginBlock, $ast.ProcessBlock, $ast.DynamicParamBlock)) {
        if ($block -and $block.Statements.Count -gt 0) { & $addError 'InvalidMetadata' 'A test file may contain only function definitions at the top level.' $block.Extent.StartLineNumber }
    }
    if ($ast.ParamBlock) { & $addError 'InvalidMetadata' 'A test file must not have a script-level param() block.' $ast.ParamBlock.Extent.StartLineNumber }

    $functions = @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })
    $testFunctions = @($functions | Where-Object {
            $_.Body.ParamBlock -and ($_.Body.ParamBlock.Attributes | Where-Object { $_.TypeName.Name -in 'MaesterTest', 'MaesterTestAttribute' })
        })
    if ($testFunctions.Count -ne 1) {
        $test.Id = $fileId
        $message = if ($testFunctions.Count -eq 0) { 'The file has no function with a [MaesterTest(...)] attribute.' } else { 'The file has more than one function with a [MaesterTest(...)] attribute.' }
        & $addError 'InvalidMetadata' $message 1
        return [pscustomobject]$test
    }

    $function = $testFunctions[0]
    $test.FunctionName = $function.Name
    $test.Line = $function.Extent.StartLineNumber
    $test.ShimCommand = Get-MtShimCommand -Function $function
    $attribute = $function.Body.ParamBlock.Attributes | Where-Object { $_.TypeName.Name -in 'MaesterTest', 'MaesterTestAttribute' } | Select-Object -First 1

    if ($attribute.PositionalArguments.Count -gt 0) {
        & $addError 'InvalidMetadata' '[MaesterTest] takes named arguments only, for example [MaesterTest(Id = ''CONTOSO.1001'', Title = ''...'')].' $attribute.Extent.StartLineNumber
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($named in $attribute.NamedArguments) {
        $name = $named.ArgumentName
        $line = $named.Extent.StartLineNumber
        if (-not $seen.Add($name)) { & $addError 'InvalidMetadata' "Property '$name' is set more than once." $line; continue }

        $definition = $null
        foreach ($key in $schema.Properties.Keys) { if ($key -eq $name) { $definition = $schema.Properties[$key]; $name = $key } }
        if (-not $definition) {
            # A property that 3.0 removed fails with its replacement in the message.
            $removed = $schema.RemovedProperties.Keys | Where-Object { $_ -eq $name } | Select-Object -First 1
            if ($removed) { & $addError 'InvalidMetadata' $schema.RemovedProperties[$removed] $line; continue }
            $hint = if ($name -in $schema.ReservedNames) { ' It is reserved for a later Maester version.' } else { ' It may come from a newer version of Maester.' }
            & $addError 'InvalidMetadata' "Unknown [MaesterTest] property '$($named.ArgumentName)'.$hint" $line
            continue
        }

        $value = ConvertFrom-MtAttributeArgument -NamedArgument $named
        if ($value.Error) { & $addError 'InvalidMetadata' "Property '$name': $($value.Error)" $line; continue }
        $values = @($value.Values)

        # (No 'continue' inside the switch: there it would only leave the switch.)
        $typeError = $null
        if ($definition.Type -eq 'bool') {
            if ($values.Count -ne 1 -or $values[0] -isnot [bool]) { $typeError = "Property '$name' must be `$true, `$false or a bare flag." }
            else { $test[$name] = $values[0] }
        } elseif ($definition.Type -eq 'string') {
            if ($values.Count -ne 1 -or $values[0] -isnot [string]) { $typeError = "Property '$name' must be a single string." }
            else { $test[$name] = $values[0] }
        } else {
            if ($values.Count -eq 0 -or ($values | Where-Object { $_ -isnot [string] })) { $typeError = "Property '$name' must be a string or a list of strings." }
            else { $test[$name] = @($values) }
        }
        if ($typeError) { & $addError 'InvalidMetadata' $typeError $line; continue }
        if ($definition.Type -eq 'bool') { continue }

        foreach ($v in @($test[$name])) {
            if ($definition.Pattern -and $v -notmatch $definition.Pattern -and -not ($name -eq 'Id' -and (Test-MtBuiltInPackCode -Code $v -Path $file))) {
                $hint = if ($name -eq 'Permission') { " Write <Service>:<Kind>:<Name>, for example 'Graph:Scope:Policy.Read.All', one permission per element; join alternatives with |." } else { '' }
                & $addError 'InvalidMetadata' "Property '$name' value '$v' is not valid.$hint" $line
            }
            if ($definition.MaxLength -and $v.Length -gt $definition.MaxLength) {
                & $addError 'InvalidMetadata' "Property '$name' value is longer than $($definition.MaxLength) characters." $line
            }
            if ($definition.AllowedValues) {
                $match = $definition.AllowedValues | Where-Object { $_ -eq $v } | Select-Object -First 1
                if (-not $match) { & $addError 'InvalidMetadata' "Property '$name' value '$v' is not one of $($definition.AllowedValues -join ', '). It may come from a newer version of Maester." $line }
            }
        }
    }

    # Normalise allowed values to their canonical spelling, and services to registry names.
    foreach ($name in [string[]]@($schema.Properties.Keys)) {
        $allowed = $schema.Properties[$name].AllowedValues
        if (-not $allowed) { continue }
        if ($schema.Properties[$name].Type -eq 'string') {
            $test[$name] = if ($test[$name]) { [string]($allowed | Where-Object { $_ -eq $test[$name] } | Select-Object -First 1) } else { $null }
        } else {
            # Assigned as a typed array: an if-expression would turn an empty list into $null.
            $test[$name] = [string[]]@($test[$name] | ForEach-Object { $v = $_; $allowed | Where-Object { $_ -eq $v } | Select-Object -First 1 } | Where-Object { $_ })
        }
    }
    if (-not $test.Lifecycle) { $test.Lifecycle = 'Stable' }
    $services = [System.Collections.Generic.List[string]]::new()
    $unregistered = [System.Collections.Generic.List[string]]::new()
    foreach ($s in @($test.Service)) {
        if ($s -eq 'None') { continue }
        $canonical = Resolve-MtServiceName -Name $s -Registry $registry
        if ($canonical) { $services.Add($canonical) }
        elseif ($BuiltIn) { & $addError 'InvalidMetadata' "Service '$s' is not in the service registry ($(@($registry.Services.Keys | Sort-Object) -join ', '))." $attribute.Extent.StartLineNumber }
        else { $unregistered.Add($s) }
    }
    $test.Service = @($services | Select-Object -Unique)
    $test.UnregisteredServices = $unregistered.ToArray()

    # Permission: <Service>:<Kind>:<Name>, alternatives joined with |. A registered service and its kind are
    # stored in their registry spelling, and an element with one space around each |. A test shipped with
    # Maester must name one of its own services and a kind the registry lists for it; a custom test keeps a
    # service or kind the registry does not know as written (a pack connector, say).
    $permissions = [System.Collections.Generic.List[string]]::new()
    foreach ($element in @($test.Permission)) {
        if ($element -notmatch $schema.Properties.Permission.Pattern) { continue }
        $alternatives = [System.Collections.Generic.List[string]]::new()
        foreach ($p in (ConvertFrom-MtPermission -Value $element)) {
            $service = Resolve-MtServiceName -Name $p.Service -Registry $registry
            $kind = $p.Kind
            if ($service) {
                $known = @($registry.Services[$service].PermissionKinds | Where-Object { $_.Kind -eq $p.Kind } | Select-Object -First 1)
                if ($known) { $kind = $known[0].Kind }
                elseif ($BuiltIn) { & $addError 'InvalidMetadata' "Permission '$element': '$($p.Kind)' is not a kind of permission of $service ($(@($registry.Services[$service].PermissionKinds.Kind) -join ', '))." $attribute.Extent.StartLineNumber }
                if ($BuiltIn -and $service -notin $test.Service) { & $addError 'InvalidMetadata' "Permission '$element': $service is not one of the services of the test. Add it to Service, or name a permission of a service the test lists." $attribute.Extent.StartLineNumber }
            } else {
                $service = $p.Service
                if ($BuiltIn) { & $addError 'InvalidMetadata' "Permission '$element': '$service' is not in the service registry ($(@($registry.Services.Keys | Sort-Object) -join ', '))." $attribute.Extent.StartLineNumber }
            }
            $text = "${service}:${kind}:$($p.Name)"
            if ($alternatives -contains $text) { & $addError 'InvalidMetadata' "Permission '$element' lists '$text' twice." $attribute.Extent.StartLineNumber; continue }
            $alternatives.Add($text)
        }
        $joined = $alternatives -join ' | '
        if ($permissions -contains $joined) { & $addError 'InvalidMetadata' "Permission '$joined' is listed twice." $attribute.Extent.StartLineNumber; continue }
        $permissions.Add($joined)
    }
    if (@($test.Permission).Count -gt 0) { $test.Permission = $permissions.ToArray() }

    # Classification: a registry value is stored as its key. A built-in test must use registry values; a
    # custom test keeps any other value as written.
    $taxonomy = Get-MtTaxonomy
    $attributeLine = $attribute.Extent.StartLineNumber
    $productKey = $null
    if ($test.Product) {
        $productKey = Resolve-MtProductKey -Name $test.Product -Taxonomy $taxonomy
        if ($productKey) { $test.Product = $productKey }
        elseif ($BuiltIn) { & $addError 'InvalidMetadata' "Product '$($test.Product)' is not a product of the taxonomy registry ($(@($taxonomy.Products.Key) -join ', '))." $attributeLine }
    }
    $related = [System.Collections.Generic.List[string]]::new()
    foreach ($p in @($test.RelatedProduct)) {
        $key = Resolve-MtProductKey -Name $p -Taxonomy $taxonomy
        if ($key) { $p = $key }
        elseif ($BuiltIn) { & $addError 'InvalidMetadata' "RelatedProduct '$p' is not a product of the taxonomy registry ($(@($taxonomy.Products.Key) -join ', '))." $attributeLine; continue }
        if ($p -eq $test.Product) { & $addError 'InvalidMetadata' "RelatedProduct must not repeat Product ('$p')." $attributeLine; continue }
        if (-not ($related | Where-Object { $_ -eq $p })) { $related.Add($p) }
    }
    $test.RelatedProduct = $related.ToArray()
    if ($test.Feature) {
        $entry = $null
        if ($productKey -and $taxonomy.Lookup.Feature[$productKey].TryGetValue($test.Feature, [ref] $entry)) { $test.Feature = $entry.Key }
        elseif ($BuiltIn -and $productKey) {
            & $addError 'InvalidMetadata' "Feature '$($test.Feature)' is not a feature of the product '$productKey' in the taxonomy registry ($(@($taxonomy.Lookup.Feature[$productKey].Values.Key | Select-Object -Unique) -join ', '))." $attributeLine
        }
    }
    if ($test.Area) {
        $entry = $null
        if ($taxonomy.Lookup.Area.TryGetValue($test.Area, [ref] $entry)) { $test.Area = $entry.Key }
        elseif ($BuiltIn) { & $addError 'InvalidMetadata' "Area '$($test.Area)' is not an area of the taxonomy registry ($(@($taxonomy.Areas.Key) -join ', '))." $attributeLine }
    }
    if ($test.ResourceType) {
        $entry = $null
        if ($taxonomy.Lookup.ResourceType.TryGetValue($test.ResourceType, [ref] $entry)) { $test.ResourceType = $entry.Key }
        elseif ($BuiltIn) { & $addError 'InvalidMetadata' "ResourceType '$($test.ResourceType)' is not a resource type of the taxonomy registry ($(@($taxonomy.ResourceTypes.Key) -join ', '))." $attributeLine }
    }

    # Mitre: technique IDs, or None alone. The IDs are checked against the pinned ATT&CK release by the
    # build and the unit tests, not here.
    if (@($test.Mitre).Count -gt 0) {
        $test.Mitre = @($test.Mitre | ForEach-Object { if ($_ -eq 'None') { 'None' } else { $_.ToUpperInvariant() } } | Select-Object -Unique)
        if ($test.Mitre -contains 'None' -and $test.Mitre.Count -gt 1) {
            & $addError 'InvalidMetadata' "Property 'Mitre' is either a list of technique IDs or the single value 'None'." $attributeLine
        }
    }
    # Control: the framework key is lowercase.
    $test.Control = @($test.Control | ForEach-Object { $parts = $_ -split ':', 2; if ($parts.Count -eq 2) { "$($parts[0].ToLowerInvariant()):$($parts[1])" } else { $_ } })

    foreach ($name in $schema.Properties.Keys) {
        $definition = $schema.Properties[$name]
        if ($definition.Required -eq 'Always' -or ($definition.Required -eq 'BuiltIn' -and $BuiltIn)) {
            if ($seen.Contains($name)) { continue }
            $waived = $false
            if ($definition.NotRequiredWhen) {
                foreach ($other in $definition.NotRequiredWhen.Keys) { if ($test[$other] -eq $definition.NotRequiredWhen[$other]) { $waived = $true } }
            }
            if (-not $waived) { & $addError 'InvalidMetadata' "[MaesterTest] property '$name' is required." $attribute.Extent.StartLineNumber }
        }
    }

    if ($test.Id -and -not ([System.IO.Path]::GetFileName($file) -ieq "Test.$($test.Id).ps1")) {
        & $addError 'InvalidMetadata' "The file name must be Test.$($test.Id).ps1." 1
    }
    if ($test.InstanceSource -and -not ($functions | Where-Object { $_.Name -eq $test.InstanceSource })) {
        & $addError 'InvalidMetadata' "InstanceSource '$($test.InstanceSource)' is not a function defined in this file." $attribute.Extent.StartLineNumber
    }

    # Parameters.
    if (-not ($function.Body.ParamBlock.Attributes | Where-Object { $_.TypeName.Name -eq 'CmdletBinding' })) {
        & $addError 'InvalidMetadata' 'The test function must have [CmdletBinding()].' $function.Body.ParamBlock.Extent.StartLineNumber
    }
    $test.Parameters = @(foreach ($parameter in $function.Body.ParamBlock.Parameters) {
            Read-MtTestParameter -ParameterAst $parameter -Tokens $tokens -HelpContent $function.GetHelpContent() -OnError $addError
        })

    $markdown = [System.IO.Path]::ChangeExtension($file, '.md')
    if (Test-Path -LiteralPath $markdown) { $test.MarkdownPath = $markdown }
    elseif (-not $BuiltIn) { & $addError 'InvalidMetadata' "The test has no Markdown file. Create $([System.IO.Path]::GetFileName($markdown)) next to it." 1 }

    if ($test.RequiresMaester) {
        $current = $ExecutionContext.SessionState.Module.Version
        $required = ConvertTo-MtRequiredVersion -Value $test.RequiresMaester
        if (-not $required) {
            & $addError 'InvalidMetadata' "The required Maester version '$($test.RequiresMaester)' is not a version number, for example 3.0." 1
        } elseif ($required -gt $current) {
            & $addError 'RequiresNewerMaester' "The test requires Maester $($test.RequiresMaester) or later; this is $current." 1
        }
    }

    [pscustomobject]$test
}

function ConvertFrom-MtAttributeArgument {
    <#
    .SYNOPSIS
    Returns the constant value(s) of a named attribute argument, or an error for anything not constant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [System.Management.Automation.Language.NamedAttributeArgumentAst] $NamedArgument
    )

    if ($NamedArgument.ExpressionOmitted) { return [pscustomobject]@{ Values = @($true); Error = $null } }
    $expression = $NamedArgument.Argument
    # ('a', 'b') is a parenthesised pipeline around an array literal.
    while ($expression -is [System.Management.Automation.Language.ParenExpressionAst]) {
        $pipeline = $expression.Pipeline
        if ($pipeline -is [System.Management.Automation.Language.PipelineAst] -and $pipeline.PipelineElements.Count -eq 1 -and
            $pipeline.PipelineElements[0] -is [System.Management.Automation.Language.CommandExpressionAst]) {
            $expression = $pipeline.PipelineElements[0].Expression
        } else {
            return [pscustomobject]@{ Values = @(); Error = 'only constant values are allowed.' }
        }
    }

    $elements = if ($expression -is [System.Management.Automation.Language.ArrayLiteralAst]) { $expression.Elements } else { @($expression) }
    $values = foreach ($e in $elements) {
        if ($e -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $e.StringConstantType -ne 'BareWord') { $e.Value }
        elseif ($e -is [System.Management.Automation.Language.VariableExpressionAst] -and $e.VariablePath.UserPath -in 'true', 'false') { $e.VariablePath.UserPath -eq 'true' }
        else { return [pscustomobject]@{ Values = @(); Error = "'$($e.Extent.Text)' is not a constant. Use quoted strings, `$true, `$false or a list such as ('a', 'b')." } }
    }
    [pscustomobject]@{ Values = @($values); Error = $null }
}

function ConvertTo-MtRequiredVersion {
    <#
    .SYNOPSIS
    Reads a required Maester version ('3', '3.0', '3.0.1') as a [version], or returns $null when it is not one.
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param(
        [Parameter(Mandatory)] [AllowNull()] [AllowEmptyString()] [object] $Value
    )

    if ($Value -is [version]) { return $Value }
    $text = "$Value".Trim()
    if ($text -match '^\d+$') { $text = "$text.0" }
    $parsed = $null
    if ([version]::TryParse($text, [ref] $parsed)) { return $parsed }
    $null
}

function Read-MtTestParameter {
    <#
    .SYNOPSIS
    Reads one parameter of a test function: aliases, type, default, allowed values, range, kind, setting and description.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [System.Management.Automation.Language.ParameterAst] $ParameterAst,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Tokens,
        [Parameter()] [AllowNull()] [object] $HelpContent,
        [Parameter(Mandatory)] [scriptblock] $OnError
    )

    $name = $ParameterAst.Name.VariablePath.UserPath
    $line = $ParameterAst.Extent.StartLineNumber
    $typeName = 'object'
    $aliases = @()
    $allowed = $null
    $range = $null
    $kind = $null
    $setting = $null
    $mandatory = $false
    foreach ($a in $ParameterAst.Attributes) {
        if ($a -is [System.Management.Automation.Language.TypeConstraintAst]) {
            $typeName = $a.TypeName.FullName.ToLowerInvariant()
            continue
        }
        switch ($a.TypeName.Name) {
            'Alias' {
                # Earlier names of a renamed parameter, which a config can still use.
                try { $aliases += @($a.PositionalArguments | ForEach-Object { $_.SafeGetValue() } | ForEach-Object { [string]$_ }) }
                catch { & $OnError 'InvalidMetadata' "Parameter '$name': the [Alias] names must be constants." $line }
            }
            'ValidateSet' {
                try { $allowed = @($a.PositionalArguments | ForEach-Object { $_.SafeGetValue() }) }
                catch { & $OnError 'InvalidMetadata' "Parameter '$name': the [ValidateSet] values must be constants." $line }
            }
            'ValidateRange' {
                if ($a.PositionalArguments.Count -eq 2) {
                    try { $range = @($a.PositionalArguments[0].SafeGetValue(), $a.PositionalArguments[1].SafeGetValue()) }
                    catch { & $OnError 'InvalidMetadata' "Parameter '$name': the [ValidateRange] limits must be constants, for example [ValidateRange(1, 365)]." $line }
                }
            }
            { $_ -in 'MaesterParameter', 'MaesterParameterAttribute' } {
                $k = $a.NamedArguments | Where-Object ArgumentName -EQ 'Kind' | Select-Object -First 1
                $s = $a.NamedArguments | Where-Object ArgumentName -EQ 'Setting' | Select-Object -First 1
                if ($k) {
                    if ($k.Argument -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $kind = $k.Argument.Value }
                    else { & $OnError 'InvalidMetadata' "Parameter '$name': [MaesterParameter] Kind must be a constant string." $line }
                }
                if ($s) {
                    if ($s.Argument -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $setting = $s.Argument.Value }
                    else { & $OnError 'InvalidMetadata' "Parameter '$name': [MaesterParameter] Setting must be a constant string." $line }
                }
                if (-not $k -and -not $s) { & $OnError 'InvalidMetadata' "Parameter '$name': [MaesterParameter] needs Kind = '<kind>', Setting = '<setting>' or both." $line }
            }
            'Parameter' {
                $m = $a.NamedArguments | Where-Object ArgumentName -EQ 'Mandatory' | Select-Object -First 1
                if ($m -and ($m.ExpressionOmitted -or $m.Argument.Extent.Text -eq '$true')) { $mandatory = $true }
            }
        }
    }
    $typeName = switch ($typeName) {
        { $_ -in 'int', 'int32', 'system.int32' } { 'int' }
        { $_ -in 'bool', 'boolean', 'system.boolean' } { 'bool' }
        { $_ -in 'switch', 'system.management.automation.switchparameter' } { 'switch' }
        { $_ -in 'string', 'system.string' } { 'string' }
        { $_ -in 'string[]', 'system.string[]' } { 'string[]' }
        { $_ -in 'object[]', 'system.object[]' } { 'object[]' }
        default { $_ }
    }

    $default = $null
    $hasDefault = $null -ne $ParameterAst.DefaultValue
    if ($hasDefault) {
        try { $default = $ParameterAst.DefaultValue.SafeGetValue() }
        catch { & $OnError 'InvalidMetadata' "Parameter '$name': the default value must be a constant." $line }
    }

    $engineOwned = $name -eq 'Instance' -or $name -like 'Mt*'
    if (-not $engineOwned) {
        if ($typeName -notin 'int', 'bool', 'switch', 'string', 'string[]', 'object[]') { & $OnError 'InvalidMetadata' "Parameter '$name': type '$typeName' is not supported. Use int, bool, switch, string or string[]." $line }
        if ($mandatory) { & $OnError 'InvalidMetadata' "Parameter '$name' must not be mandatory: a test must run with an empty configuration." $line }
        if ($setting) {
            # A setting is a value the whole run shares, declared once in the settings registry. The test's
            # parameter must agree with it, and takes the setting's kind when it names none.
            $entry = (Get-MtSettingRegistry).Settings[$setting]
            if ($entry) {
                if ($entry.Type -and $entry.Type -ne $typeName) { & $OnError 'InvalidMetadata' "Parameter '$name': setting '$setting' is a $($entry.Type), but the parameter is a $typeName." $line }
                if ($entry.Kind) {
                    if (-not $kind) { $kind = $entry.Kind }
                    elseif ($kind -ne $entry.Kind) { & $OnError 'InvalidMetadata' "Parameter '$name': setting '$setting' has kind $($entry.Kind), but the parameter declares $kind." $line }
                }
            } elseif ($setting -notmatch '^[A-Za-z][A-Za-z0-9]*\.[A-Za-z][A-Za-z0-9.]*$') {
                # A pack names its own settings Namespace.Key; a built-in name must be in the registry.
                & $OnError 'InvalidMetadata' "Parameter '$name': '$setting' is not a registered setting. Add it to assets/MaesterSettings.psd1, or use a Namespace.Key name for a pack's setting." $line
            }
        } elseif ($typeName -eq 'object[]') {
            & $OnError 'InvalidMetadata' "Parameter '$name': type 'object[]' is only for a parameter bound to a setting, for example [MaesterParameter(Setting = 'EmergencyAccessAccounts')]." $line
        }
    }

    # Description: a comment directly above the parameter, else .PARAMETER help.
    $description = $null
    $start = $ParameterAst.Extent.StartOffset
    # Consecutive # lines directly above the parameter form one description.
    $before = @($Tokens | Where-Object { $_.Extent.EndOffset -le $start -and $_.Kind -ne 'NewLine' })
    $lines = [System.Collections.Generic.List[string]]::new()
    $expectedLine = $ParameterAst.Extent.StartLineNumber - 1
    for ($i = $before.Count - 1; $i -ge 0; $i--) {
        $token = $before[$i]
        if ($token.Kind -ne 'Comment' -or $token.Extent.EndLineNumber -lt $expectedLine) { break }
        $lines.Insert(0, ($token.Text -replace '^<#|#>$', '' -replace '^#\s?', '').Trim())
        $expectedLine = $token.Extent.StartLineNumber - 1
    }
    if ($lines.Count -gt 0) { $description = (($lines | Where-Object { $_ }) -join ' ').Trim() }
    if (-not $description) {
        # A comment between the attributes and the variable: [Parameter()] # Description. [switch] $Name
        $inside = $Tokens | Where-Object { $_.Kind -eq 'Comment' -and $_.Extent.StartOffset -ge $start -and $_.Extent.EndOffset -le $ParameterAst.Name.Extent.StartOffset } | Select-Object -Last 1
        if ($inside) { $description = ($inside.Text -replace '^<#|#>$', '' -replace '^#\s?', '').Trim() }
    }
    if (-not $description -and $HelpContent -and $HelpContent.Parameters -and $HelpContent.Parameters.ContainsKey($name.ToUpperInvariant())) {
        $description = $HelpContent.Parameters[$name.ToUpperInvariant()].Trim()
    }

    [pscustomobject]@{
        Name          = $name
        Aliases       = @($aliases)
        Type          = $typeName
        Default       = $default
        HasDefault    = $hasDefault
        AllowedValues = $allowed
        Range         = $range
        Kind          = $kind
        Setting       = $setting
        Description   = $description
        EngineOwned   = $engineOwned
    }
}

function Get-MtTestSchema {
    <#
    .SYNOPSIS
    Returns the [MaesterTest] schema table (assets/MaesterTestSchema.psd1). Cached for the session.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    if (-not $script:__MtTestSchema) {
        $script:__MtTestSchema = Import-PowerShellDataFile -Path (Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/MaesterTestSchema.psd1')
    }
    $script:__MtTestSchema
}

function Get-MtServiceRegistry {
    <#
    .SYNOPSIS
    Returns the service registry (assets/MaesterServiceRegistry.psd1), layered with the services of pack connectors. Cached for the session.

    .DESCRIPTION
    The registry is layered (Maester Packs design, section 6.3): the built-in entries, then one entry per
    connector of a pack that passed the loader gate (Register-MtPackService), with Probe set to the
    connector's service name and Pack to the pack's ID. -BuiltInOnly returns the built-in entries alone.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter()] [switch] $BuiltInOnly
    )
    if (-not $script:__MtServiceRegistry) {
        $script:__MtServiceRegistry = Import-PowerShellDataFile -Path (Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/MaesterServiceRegistry.psd1')
    }
    if ($BuiltInOnly -or -not $script:__MtPackServices -or $script:__MtPackServices.Count -eq 0) { return $script:__MtServiceRegistry }
    if (-not $script:__MtLayeredServiceRegistry) {
        $services = @{}
        foreach ($k in $script:__MtServiceRegistry.Services.Keys) { $services[$k] = $script:__MtServiceRegistry.Services[$k] }
        foreach ($k in $script:__MtPackServices.Keys) { if (-not $services.ContainsKey($k)) { $services[$k] = $script:__MtPackServices[$k] } }
        $script:__MtLayeredServiceRegistry = @{ SchemaVersion = $script:__MtServiceRegistry.SchemaVersion; Services = $services }
    }
    $script:__MtLayeredServiceRegistry
}

function Get-MtSettingRegistry {
    <#
    .SYNOPSIS
    Returns the settings registry: assets/MaesterSettings.psd1 plus the settings of the packs in the run.

    .DESCRIPTION
    A pack declares its settings, named Namespace.Key, under Settings in its maester-pack.json, and
    Register-MtPackService adds those of the packs that passed the loader gate. A pack cannot replace a
    built-in setting. Cached for the session; the cache is dropped whenever the pack set changes.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    if (-not $script:__MtSettingsRegistry) {
        $script:__MtSettingsRegistry = Import-PowerShellDataFile -Path (Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/MaesterSettings.psd1')
    }
    if (-not $script:__MtLayeredSettingRegistry) {
        $settings = @{}
        foreach ($key in $script:__MtSettingsRegistry.Settings.Keys) { $settings[$key] = $script:__MtSettingsRegistry.Settings[$key] }
        if ($script:__MtPackSettings) {
            foreach ($key in $script:__MtPackSettings.Keys) { if (-not $settings.ContainsKey($key)) { $settings[$key] = $script:__MtPackSettings[$key] } }
        }
        $script:__MtLayeredSettingRegistry = @{ SchemaVersion = $script:__MtSettingsRegistry.SchemaVersion; Settings = $settings }
    }
    $script:__MtLayeredSettingRegistry
}

function Get-MtParameterKindRegistry {
    <#
    .SYNOPSIS
    Returns the parameter-kind registry (assets/MaesterParameterKinds.psd1). Cached for the session.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    if (-not $script:__MtParameterKinds) {
        $script:__MtParameterKinds = Import-PowerShellDataFile -Path (Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/MaesterParameterKinds.psd1')
    }
    $script:__MtParameterKinds
}

function Resolve-MtServiceName {
    <#
    .SYNOPSIS
    Returns the registry name of a service name or alias, case-insensitively, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter()] [hashtable] $Registry = (Get-MtServiceRegistry)
    )
    foreach ($key in $Registry.Services.Keys) {
        if ($key -eq $Name) { return $key }
        if (@($Registry.Services[$key].Aliases) -contains $Name) { return $key }
    }
    $null
}
