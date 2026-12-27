# The emulated Graph tenant of Enable-MtGraphFixture -Mode Emulate (Maester.Engine.Backup.Restore.MtGraphEmulator).
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force

    function New-TestEmulator {
        $emulator = [Maester.Engine.Backup.Restore.MtGraphEmulator]::new()
        $group = [Maester.Engine.Backup.Restore.MtGraphEmulatorType]::new()
        $group.Type = 'entra/group'; $group.Path = '/groups'; $group.Writable = $true
        $group.Children['members'] = '/groups/{id}/members'
        $group.DeletedPath = '/directory/deletedItems/{id}'; $group.RestorePath = '/directory/deletedItems/{id}/restore'
        $emulator.AddType($group)
        $app = [Maester.Engine.Backup.Restore.MtGraphEmulatorType]::new()
        $app.Type = 'entra/application'; $app.Path = '/applications'; $app.Writable = $true
        $emulator.AddType($app)
        $other = [Maester.Engine.Backup.Restore.MtGraphEmulatorType]::new()
        $other.Type = 'other/application'; $other.Path = '/applications'
        $emulator.AddType($other)
        $policy = [Maester.Engine.Backup.Restore.MtGraphEmulatorType]::new()
        $policy.Type = 'entra/authorization-policy'; $policy.Path = '/policies/authorizationPolicy'; $policy.Singleton = $true
        $policy.Aliases = [string[]]@('/policies/authorizationPolicy/authorizationPolicy')
        $emulator.AddType($policy)
        $emulator.Seed('entra/group', 'fa4efa4e-0000-4000-8000-00000000d001', '{"displayName":"O''Brien team","members":["fa4efa4e-0000-4000-8000-00000000a001"]}', $false)
        $emulator.Seed('entra/group', 'fa4efa4e-0000-4000-8000-00000000d002', '{"displayName":"Deleted team"}', $true)
        $emulator.Seed('other/application', 'fa4efa4e-0000-4000-8000-00000000e001', '{"displayName":"Other app"}', $false)
        $emulator.Seed('entra/authorization-policy', '', '{"id":"authorizationPolicy","allowInvitesFrom":"everyone"}', $false)
        $emulator
    }
}

Describe 'MtGraphEmulator' {
    It 'removes a child reference, and deletes an object from the recycle bin for good' {
        $e = New-TestEmulator
        $e.Handle('DELETE', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001/members/fa4efa4e-0000-4000-8000-00000000a001/$ref', $null).Status | Should -Be 204
        ($e.GetObject('entra/group', 'fa4efa4e-0000-4000-8000-00000000d001') | ConvertFrom-Json).members.Count | Should -Be 0
        $e.Handle('DELETE', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001/members/fa4efa4e-0000-4000-8000-00000000a001/$ref', $null).Status | Should -Be 404
        $e.Handle('GET', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001/members/fa4efa4e-0000-4000-8000-00000000a001/$ref', $null).Status | Should -Be 405

        $e.IsDeleted('entra/group', 'fa4efa4e-0000-4000-8000-00000000d002') | Should -BeTrue
        $e.Handle('DELETE', 'v1.0/directory/deletedItems/fa4efa4e-0000-4000-8000-00000000d002', $null).Status | Should -Be 204
        $e.IsDeleted('entra/group', 'fa4efa4e-0000-4000-8000-00000000d002') | Should -BeFalse
        $e.Handle('GET', 'v1.0/directory/deletedItems/fa4efa4e-0000-4000-8000-00000000d002', $null).Status | Should -Be 404
    }

    It 'reads an object with $select and filters a collection on displayName' {
        $e = New-TestEmulator
        $r = $e.Handle('GET', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001?$select=displayName', $null)
        $r.Status | Should -Be 200
        $o = $r.Body | ConvertFrom-Json
        @($o.PSObject.Properties.Name) | Should -Be @('displayName', 'id')
        $o.displayName | Should -Be "O'Brien team"
        $filter = [uri]::EscapeDataString("displayName eq 'O''Brien team'")
        ($e.Handle('GET', "v1.0/groups?`$filter=$filter", $null).Body | ConvertFrom-Json).value.Count | Should -Be 1
        ($e.Handle('GET', 'v1.0/groups?$filter=startswith(displayName,''o'')', $null).Body | ConvertFrom-Json).value.Count | Should -Be 1
        ($e.Handle('GET', 'v1.0/groups?$filter=startswith(displayName,''Nobody'')', $null).Body | ConvertFrom-Json).value.Count | Should -Be 0
        $e.Handle('GET', 'v1.0/groups?$filter=mailNickname eq ''x''', $null).Status | Should -Be 400
    }

    It 'remembers a PATCH, a create, a member added and an undelete' {
        $e = New-TestEmulator
        $e.Handle('PATCH', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001', '{"description":"x"}').Status | Should -Be 204
        ($e.GetObject('entra/group', 'fa4efa4e-0000-4000-8000-00000000d001') | ConvertFrom-Json).description | Should -Be 'x'
        $created = $e.Handle('POST', 'https://graph.microsoft.com/v1.0/groups', '{"displayName":"New"}')
        $created.Status | Should -Be 201
        ($created.Body | ConvertFrom-Json).id | Should -Be 'fa4efa4e-eeee-4000-8000-000000000001'
        $ref = '{"@odata.id":"https://graph.microsoft.com/v1.0/directoryObjects/fa4efa4e-0000-4000-8000-00000000a002"}'
        $e.Handle('POST', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001/members/$ref', $ref).Status | Should -Be 204
        $e.Handle('POST', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001/members/$ref', $ref).Status | Should -Be 400
        ($e.Handle('GET', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001/members?$select=id', $null).Body | ConvertFrom-Json).value.id | Should -HaveCount 2
        $e.Handle('GET', 'v1.0/directory/deletedItems/fa4efa4e-0000-4000-8000-00000000d002', $null).Status | Should -Be 200
        $e.Handle('POST', 'v1.0/directory/deletedItems/fa4efa4e-0000-4000-8000-00000000d002/restore', $null).Status | Should -Be 200
        $e.IsDeleted('entra/group', 'fa4efa4e-0000-4000-8000-00000000d002') | Should -BeFalse
        $e.Handle('GET', 'v1.0/directory/deletedItems/fa4efa4e-0000-4000-8000-00000000d002', $null).Status | Should -Be 404
        $e.Handle('DELETE', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d002', $null).Status | Should -Be 204
        $e.IsDeleted('entra/group', 'fa4efa4e-0000-4000-8000-00000000d002') | Should -BeTrue
        @($e.Writes).Count | Should -Be 6
    }

    It 'writes a singleton at the path its recipe uses' {
        $e = New-TestEmulator
        $e.Handle('PATCH', 'beta/policies/authorizationPolicy/authorizationPolicy', '{"allowInvitesFrom":"none"}').Status | Should -Be 204
        ($e.Handle('GET', 'beta/policies/authorizationPolicy', $null).Body | ConvertFrom-Json).allowInvitesFrom | Should -Be 'none'
    }

    It 'lists every type of a shared collection path and creates in the writable one' {
        $e = New-TestEmulator
        ($e.Handle('GET', 'v1.0/applications', $null).Body | ConvertFrom-Json).value.Count | Should -Be 1
        $e.Handle('GET', 'v1.0/applications/fa4efa4e-0000-4000-8000-00000000e001', $null).Status | Should -Be 200
        $id = ($e.Handle('POST', 'v1.0/applications', '{"displayName":"Mine"}').Body | ConvertFrom-Json).id
        $e.Keys('entra/application') | Should -Be @($id)
    }

    It 'never gives a new object the id of a seeded one' {
        $e = New-TestEmulator
        $e.Seed('entra/group', 'fa4efa4e-eeee-4000-8000-000000000001', '{"displayName":"Seeded"}', $false)
        $id = ($e.Handle('POST', 'v1.0/groups', '{"displayName":"New"}').Body | ConvertFrom-Json).id
        $id | Should -Be 'fa4efa4e-eeee-4000-8000-000000000002'
        ($e.GetObject('entra/group', 'fa4efa4e-eeee-4000-8000-000000000001') | ConvertFrom-Json).displayName | Should -Be 'Seeded'
    }

    It 'answers matching requests with a fault as often as it is told' {
        $e = New-TestEmulator
        $fault = [Maester.Engine.Backup.Restore.MtGraphEmulatorFault]::new()
        $fault.Method = 'PATCH'; $fault.Path = '^/groups/'; $fault.Status = 429; $fault.Times = 1
        $e.AddFault($fault)
        $e.Handle('PATCH', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001', '{"description":"x"}').Status | Should -Be 429
        $e.Handle('PATCH', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001', '{"description":"x"}').Status | Should -Be 204
    }

    It 'tells a path it does not know from an object that is not there' {
        $e = New-TestEmulator
        $missing = $e.Handle('GET', 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000dfff', $null)
        $missing.Status | Should -Be 404
        $missing.Unrouted | Should -BeFalse
        $unknown = $e.Handle('GET', 'v1.0/devices/fa4efa4e-0000-4000-8000-00000000dfff', $null)
        $unknown.Status | Should -Be 404
        $unknown.Unrouted | Should -BeTrue
        $e.Unrouted | Should -Be @('GET /devices/fa4efa4e-0000-4000-8000-00000000dfff')
    }
}

Describe 'Enable-MtGraphFixture -Mode Emulate' {
    AfterEach { $null = Disable-MtGraphFixture }

    It 'needs a live.json' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'empty'
        $null = New-Item -Path $folder -ItemType Directory -Force
        { Enable-MtGraphFixture -Mode Emulate -Path $TestDrive -Scenario empty } | Should -Throw '*live.json*'
    }

    It 'answers the Graph transport from the emulated tenant and lists the requests' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'one-group'
        $null = New-Item -Path $folder -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'live.json') -Value '{"objects":[{"type":"entra/group","key":"fa4efa4e-0000-4000-8000-00000000d001","object":{"displayName":"One"}}]}'
        $status = Enable-MtGraphFixture -Mode Emulate -Path $TestDrive -Scenario one-group
        $status.Mode | Should -Be 'Emulate'
        InModuleScope Maester {
            (Invoke-MtGraphTransport -Method GET -Uri 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000d001' -OutputType PSObject).displayName | Should -Be 'One'
            { Invoke-MtGraphTransport -Method GET -Uri 'v1.0/groups/fa4efa4e-0000-4000-8000-00000000dfff' -OutputType PSObject } | Should -Throw '*NotFound*'
            (Get-MgContext).TenantId | Should -Not -BeNullOrEmpty
            $batch = '{"requests":[{"id":"1","method":"GET","url":"/groups/fa4efa4e-0000-4000-8000-00000000d001"},{"id":"2","method":"GET","url":"/groups/fa4efa4e-0000-4000-8000-00000000dfff"}]}'
            $answer = Invoke-MtGraphTransport -Method POST -Uri 'v1.0/$batch' -Body $batch -OutputType PSObject
            ($answer.responses | Where-Object id -EQ '1').status | Should -Be 200
            ($answer.responses | Where-Object id -EQ '1').body.displayName | Should -Be 'One'
            ($answer.responses | Where-Object id -EQ '2').status | Should -Be 404
        }
        $after = Get-MtGraphFixtureStatus
        @($after.Requests).Count | Should -Be 4
        $after.MissingCount | Should -Be 0
    }

    It 'fails a path the emulated tenant does not know as a missing fixture, not as a 404' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'no-devices'
        $null = New-Item -Path $folder -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'live.json') -Value '{"objects":[]}'
        $null = Enable-MtGraphFixture -Mode Emulate -Path $TestDrive -Scenario no-devices
        InModuleScope Maester {
            $caught = $null
            try { Invoke-MtGraphTransport -Method GET -Uri 'v1.0/notAType/fa4efa4e-0000-4000-8000-00000000dfff' -OutputType Json } catch { $caught = $_ }
            $caught.FullyQualifiedErrorId | Should -Match 'MtGraphFixtureMissing'
            (Get-MtBackupGraphError -ErrorRecord $caught).Status | Should -Not -Be 404
        }
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 1
    }
}
