# The live restore eval's recipe section and mock data sanitizer (Maester.Engine.Backup.Restore.MtRestoreEval*).
BeforeDiscovery {
    function New-RecipeJson([string] $Eval, [switch] $Singleton) {
        if ($Singleton) {
            return '{"type":"entra/x","apiVersion":"v1.0","listPath":"/x","itemPath":"/x","singleton":true,"operations":["update"],"eval":' + $Eval + '}'
        }
        '{"type":"entra/x","apiVersion":"v1.0","listPath":"/x","itemPath":"/x/{id}","operations":["update","create"],' +
        '"children":[{"property":"members","addPath":"/x/{id}/members/$ref","addBody":"{}"}],"eval":' + $Eval + '}'
    }
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
}

Describe 'MtRestoreEval' {
    It 'renders the create body with the name and a letters-and-digits nickname' {
        $recipe = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse('{"type":"entra/x","apiVersion":"v1.0","listPath":"/x","itemPath":"/x/{id}","operations":["update","create"],"eval":{"create":{"displayName":"{name}","mailNickname":"{nickname}","tags":["{name}"]},"change":{"description":"x"}}}')
        $name = [Maester.Engine.Backup.Restore.MtRestoreEval]::NameFor('entra/group', '20261227T090000Z')
        $name | Should -Be 'MaesterRestoreEval-group-20261227T090000Z'
        $body = $recipe.Eval.RenderCreate($name) | ConvertFrom-Json
        $body.displayName | Should -Be $name
        $body.mailNickname | Should -Be 'MaesterRestoreEvalgroup20261227T090000Z'
        $body.tags | Should -Be @($name)
    }

    It 'shortens two names that start alike to different names' {
        $policy = [Maester.Engine.Backup.Restore.MtRestoreEval]::NameFor('exchange/hosted-content-filter-policy', '20261230T101500Z-a1b2c3', 64)
        $rule = [Maester.Engine.Backup.Restore.MtRestoreEval]::NameFor('exchange/hosted-content-filter-rule', '20261230T101500Z-a1b2c3', 64)
        $policy.Length | Should -BeLessOrEqual 64
        $rule.Length | Should -BeLessOrEqual 64
        $policy | Should -Not -Be $rule
        $policy | Should -BeLike 'MaesterRestoreEval-*-20261230T101500Z-a1b2c3'
    }

    It 'finds the values a test object must never hold' {
        $recipe = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse('{"type":"entra/x","apiVersion":"v1.0","listPath":"/x","itemPath":"/x/{id}","operations":["update","create"],"eval":{"create":{"displayName":"{name}","state":"disabled"},"change":{"state":"enabledForReportingButNotEnforced"},"never":[{"property":"state","value":"enabled","reason":"could lock people out"},{"property":"a.trusted","value":"true","reason":"trust"}]}}')
        @($recipe.Eval.Violations('{"state":"enabled"}')) | Should -Be @('state = enabled: could lock people out')
        @($recipe.Eval.Violations('{"state":"Enabled"}')).Count | Should -Be 1
        @($recipe.Eval.Violations('{"a":{"trusted":true}}')).Count | Should -Be 1
        @($recipe.Eval.Violations('{"state":"disabled","a":{"trusted":false}}')).Count | Should -Be 0
        @($recipe.Eval.Violations('not json')).Count | Should -Be 0
    }

    It 'refuses an eval section that <Name>' -ForEach @(
        @{ Name = 'is on a singleton'; Json = (New-RecipeJson '{"create":{"displayName":"{name}"},"change":{"a":1}}' -Singleton); Message = '*singleton*' }
        @{ Name = 'has no {name} in the display name'; Json = (New-RecipeJson '{"create":{"displayName":"Test"},"change":{"a":1}}'); Message = '*{name}*' }
        @{ Name = 'puts text before {name} in the display name'; Json = (New-RecipeJson '{"create":{"displayName":"Test-{name}"},"change":{"a":1}}'); Message = '*start with {name}*' }
        @{ Name = 'changes the display name to one without the prefix'; Json = (New-RecipeJson '{"create":{"displayName":"{name}"},"change":{"displayName":"Renamed"}}'); Message = '*eval.change.displayName*' }
        @{ Name = 'has no change'; Json = (New-RecipeJson '{"create":{"displayName":"{name}"}}'); Message = '*eval.change*' }
        @{ Name = 'breaks its own never rule'; Json = (New-RecipeJson '{"create":{"displayName":"{name}","state":"enabled"},"change":{"a":1},"never":[{"property":"state","value":"enabled","reason":"r"}]}'); Message = '*breaks its own rule*' }
        @{ Name = 'names a child the recipe does not have'; Json = (New-RecipeJson '{"create":{"displayName":"{name}"},"change":{"a":1},"child":"owners"}'); Message = '*eval.child*' }
        @{ Name = 'has a purge path without {id}'; Json = (New-RecipeJson '{"create":{"displayName":"{name}"},"change":{"a":1},"purgePath":"/deleted"}'); Message = '*purgePath*' }
    ) {
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($Json) } | Should -Throw $Message
    }

    It 'gives every shipped recipe with an eval a body that creates a test object' {
        $recipes = & (Get-Module Maester) { Get-MtRestoreRecipe }
        $withEval = @($recipes.Values | Where-Object { $_.Eval })
        $withEval.Count | Should -BeGreaterThan 0
        foreach ($recipe in $withEval) {
            ($recipe.Eval.RenderCreate('MaesterRestoreEval-x-1') | ConvertFrom-Json).($recipe.Eval.NameProperty) | Should -Be 'MaesterRestoreEval-x-1'
        }
        $recipes['entra/conditional-access-policy'].Eval.Violations('{"state":"enabled"}').Count | Should -Be 1
        ($recipes['entra/conditional-access-policy'].Eval.RenderCreate('n') | ConvertFrom-Json).state | Should -Be 'disabled'
    }
}

Describe 'MtRestoreEvalSanitizer' {
    BeforeEach {
        $tenant = '11111111-2222-4333-8444-555555555555'
        $s = [Maester.Engine.Backup.Restore.MtRestoreEvalSanitizer]::new($tenant, [string[]]@('tailspin.com', 'tailspin.onmicrosoft.com'))
    }

    It 'replaces the tenant id, every other id, the domains and mapped text' {
        $s.MapText('MaesterRestoreEval-group-20261227T090000Z', 'Contoso restore eval group')
        $text = '{"t":"11111111-2222-4333-8444-555555555555","a":"aaaaaaaa-2222-4333-8444-555555555555","b":"AAAAAAAA-2222-4333-8444-555555555555","upn":"x@tailspin.onmicrosoft.com","mail":"y@mail.tailspin.com","n":"MaesterRestoreEval-group-20261227T090000Z"}'
        $clean = $s.Sanitize($text) | ConvertFrom-Json
        $clean.t | Should -Be 'fa4efa4e-0000-4000-8000-000000000000'
        $clean.a | Should -Be 'fa4efa4e-0000-4000-8000-000000000101'
        $clean.b | Should -Be $clean.a
        $clean.upn | Should -Be 'x@contoso.onmicrosoft.example'
        $clean.mail | Should -Be 'y@mail.contoso.example'
        $clean.n | Should -Be 'Contoso restore eval group'
        @($s.Leftovers($s.Sanitize($text))).Count | Should -Be 0
    }

    It 'replaces security identifiers, which hold an object id' {
        $clean = $s.Sanitize('{"a":"S-1-12-1-1442341784-1177360397-1371931780-2393066685","b":"S-1-5-21-1-2-3-500","c":"S-1-12-1-1442341784-1177360397-1371931780-2393066685"}') | ConvertFrom-Json
        $clean.a | Should -Be 'S-1-12-1-1000-1000-1000-1'
        $clean.b | Should -Be 'S-1-12-1-1000-1000-1000-2'
        $clean.c | Should -Be $clean.a
        @($s.Leftovers('S-1-12-1-1-2-3-4')) | Should -Be @('S-1-12-1-1-2-3-4')
        @($s.Leftovers($clean.a)).Count | Should -Be 0
    }

    It 'replaces email addresses and initial domains it was not told about' {
        $clean = $s.Sanitize('{"a":"Jane.Doe@northwind-real.com","b":"northwindreal.onmicrosoft.com","c":"jane.doe@northwind-real.com","d":"someone@contoso.example"}') | ConvertFrom-Json
        $clean.a | Should -Be 'user1@contoso.example'
        $clean.b | Should -Be 'contoso.onmicrosoft.example'
        $clean.c | Should -Be $clean.a
        $clean.d | Should -Be 'someone@contoso.example'
        @($s.Leftovers('mail jane@northwind-real.com at northwindreal.onmicrosoft.com')) | Should -Be @('jane@northwind-real.com', 'northwind-real.com', 'northwindreal.onmicrosoft.com')
        @($s.Leftovers('someone@contoso.example')).Count | Should -Be 0
    }

    It 'keeps JSON valid when an address holds an escape, and leaves @odata keys alone' {
        $clean = $s.Sanitize('{"@odata.type":"#microsoft.graph.group","d":"alice\u002Bops@northwind-real.com"}')
        $parsed = $clean | ConvertFrom-Json
        $parsed.'@odata.type' | Should -Be '#microsoft.graph.group'
        $parsed.d | Should -BeLike '*@contoso.example'
        @($s.Leftovers($clean)).Count | Should -Be 0
    }

    It 'lists what still looks real' {
        @($s.Leftovers('{"a":"bbbbbbbb-2222-4333-8444-555555555555","d":"tailspin.com","z":"00000000-0000-0000-0000-000000000000"}')) |
            Should -Be @('bbbbbbbb-2222-4333-8444-555555555555', 'tailspin.com')
    }

    It 'keeps a chosen fake id ahead of the next free one, in a copy only' {
        $copy = $s.Copy()
        $copy.MapId('cccccccc-2222-4333-8444-555555555555', 'fa4efa4e-eeee-4000-8000-000000000001')
        $copy.Sanitize('cccccccc-2222-4333-8444-555555555555') | Should -Be 'fa4efa4e-eeee-4000-8000-000000000001'
        $s.Sanitize('cccccccc-2222-4333-8444-555555555555') | Should -Be 'fa4efa4e-0000-4000-8000-000000000101'
        { $s.MapId('cccccccc-2222-4333-8444-555555555555', 'not-fake') } | Should -Throw '*fa4efa4e*'
    }

    It 'leaves OData annotations on a property and the all-zero id alone' {
        $clean = $s.Sanitize('{"rules@odata.context":"x","f":"00000000-0000-0000-0000-000000000000"}')
        $clean | Should -Be '{"rules@odata.context":"x","f":"00000000-0000-0000-0000-000000000000"}'
        $s.Sanitize('mail ops@data.partner-real.com') | Should -BeLike 'mail *@contoso.example'
    }

    It 'replaces the Exchange Online servers and forest that hold the tenant' {
        $clean = $s.Sanitize('CN=x,DC=NAMP123A004,DC=PROD,DC=OUTLOOK,DC=COM on MWHP123A04DC001.NAMP123A004.PROD.OUTLOOK.COM')
        $clean | Should -Be 'CN=x,DC=SERVER01,DC=PROD,DC=OUTLOOK,DC=EXAMPLE on SERVER01.PROD.OUTLOOK.EXAMPLE'
        @($s.Leftovers('MWHP123A04DC001.NAMP123A004.PROD.OUTLOOK.COM')).Count | Should -Be 1
    }

    It 'replaces a Teams policy''s ConfigId' {
        $s.Sanitize('{"ConfigId":"rFtt62tv72PrEiFz85","Identity":"Tag:x"}') | Should -Be '{"ConfigId":"fa4efa4eConfigId","Identity":"Tag:x"}'
    }

    It 'keeps the shape of an id that is not a GUID' {
        $copy = $s.Copy()
        $copy.IdFor('3') | Should -Be '3'
        $copy.IdFor('jane@northwind-real.com') | Should -BeLike '*@contoso.example'
        $prefixed = $copy.IdFor('T_dddddddd-2222-4333-8444-555555555555')
        $prefixed | Should -BeLike 'T_fa4efa4e-*'
        $copy.Sanitize('/policies/T_dddddddd-2222-4333-8444-555555555555/assign') | Should -Be "/policies/$prefixed/assign"
    }

    It 'replaces a created object''s id that is not a GUID where it is a whole path segment or string' {
        $copy = $s.Copy()
        $copy.MapId('7', 'fa4efa4e-eeee-4000-8000-000000000001')
        $copy.MapId('T_eeeeeeee-2222-4333-8444-555555555555', 'fa4efa4e-eeee-4000-8000-000000000002')
        $copy.Sanitize('{"id":"7","n":"17","p":"/tags/7/assign"}') | Should -Be '{"id":"fa4efa4e-eeee-4000-8000-000000000001","n":"17","p":"/tags/fa4efa4e-eeee-4000-8000-000000000001/assign"}'
        $copy.Sanitize('/p/T_eeeeeeee-2222-4333-8444-555555555555') | Should -Be '/p/fa4efa4e-eeee-4000-8000-000000000002'
    }
}
