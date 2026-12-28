# The result fields a report needs beyond the rows: the framework catalogues (Frameworks), the packs of the run
# (Packs), the previous run (Previous), and on rows the facts of a family instance (Fields) and the test a
# benchmark shim returns (ShimOf). See website/docs/result-schema.md.

BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
    $script:repoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path
}

Describe 'Get-MtResultFramework' {
    It 'Returns nothing when no row names a framework' {
        InModuleScope Maester {
            @(Get-MtResultFramework -InputObject @([pscustomobject]@{ Benchmark = $null; Control = @() })) | Should -BeNullOrEmpty
        }
    }

    It 'Lists the whole catalogue of a framework a row names, with its facts and without Related' {
        InModuleScope Maester {
            $row = [pscustomobject]@{ Benchmark = [pscustomobject]@{ Framework = 'cis-m365'; Requirement = '1.1.1' }; Control = @('cis-m365:1.1.1') }
            $cis = @(Get-MtResultFramework -InputObject @($row)) | Where-Object Key -EQ 'cis-m365'
            $cis.Complete | Should -BeTrue
            $cis.Name | Should -Not -BeNullOrEmpty
            $cis.Version | Should -Not -BeNullOrEmpty
            @($cis.Requirements).Count | Should -BeGreaterThan 100
            $first = $cis.Requirements | Where-Object Id -EQ '1.1.1'
            $first.Level | Should -Be 'L1'
            $first.PSObject.Properties.Name | Should -Not -Contain 'Related'
        }
    }

    It 'Lists only the named requirements of a large catalogue, and says it is not complete' {
        InModuleScope Maester {
            $row = [pscustomobject]@{ Benchmark = $null; Control = @('ism:ISM-1403') }
            $ism = @(Get-MtResultFramework -InputObject @($row)) | Where-Object Key -EQ 'ism'
            $ism.Complete | Should -BeFalse
            @($ism.Requirements.Id) | Should -Be @('ISM-1403')
        }
    }

    It 'Lists the named NIST SP 800-53 controls with their title and family' {
        InModuleScope Maester {
            $row = [pscustomobject]@{ Benchmark = $null; Control = @('nist-800-53-r5:AC-2', 'nist-800-53-r5:IA-2(1)') }
            $nist = @(Get-MtResultFramework -InputObject @($row)) | Where-Object Key -EQ 'nist-800-53-r5'
            $nist.Complete | Should -BeFalse
            @($nist.Requirements.Id) | Should -Be @('AC-2', 'IA-2(1)')
            ($nist.Requirements | Where-Object Id -EQ 'AC-2').Family | Should -Be 'Access Control'
        }
    }

    It 'Keeps two NIST statement IDs under the same parent without adding a match for the whole control' {
        InModuleScope Maester {
            $row = [pscustomobject]@{ Control = @('nist-800-53-r5:IA-5c', 'nist-800-53-r5:IA-5g', 'nist-800-53-r5:IA-5c') }
            $nist = Get-MtResultFramework -InputObject $row
            $nist.Complete | Should -BeFalse
            @($nist.Requirements.Id) | Should -BeExactly @('IA-5c', 'IA-5g')
            foreach ($statement in $nist.Requirements) {
                $statement.ParentId | Should -BeExactly 'IA-5'
                $statement.Title | Should -Be 'Authenticator Management'
                $statement.Family | Should -Be 'Identification and Authentication'
            }
        }
    }

    It 'Keeps the enhancement as the parent of a NIST statement and lists it separately only when named' {
        InModuleScope Maester {
            $row = [pscustomobject]@{ Control = @('nist-800-53-r5:SC-7(10)(a)') }
            $nist = Get-MtResultFramework -InputObject $row
            @($nist.Requirements.Id) | Should -BeExactly @('SC-7(10)(a)')
            $nist.Requirements[0].ParentId | Should -BeExactly 'SC-7(10)'
            $row.Control += 'nist-800-53-r5:SC-7(10)'
            $both = Get-MtResultFramework -InputObject $row
            @($both.Requirements.Id) | Should -BeExactly @('SC-7(10)', 'SC-7(10)(a)')
            $both.Requirements[0].PSObject.Properties.Name | Should -Not -Contain 'ParentId'
            $both.Requirements[1].Title | Should -Be $both.Requirements[0].Title
        }
    }

    It 'Does not guess a NIST statement from an unknown ID or suffix' {
        InModuleScope Maester {
            $row = [pscustomobject]@{ Control = @('nist-800-53-r5:ZZ-999a', 'nist-800-53-r5:IA-5z', 'nist-800-53-r5:IA-5C', 'nist-800-53-r5:SC-7(10)(z)') }
            (Get-MtResultFramework -InputObject $row).Requirements | Should -BeNullOrEmpty
        }
    }

    It 'Gives no entry for a framework Maester does not ship' {
        InModuleScope Maester {
            $__MtSession.DiscoveredFramework = $null
            @(Get-MtResultFramework -InputObject @([pscustomobject]@{ Benchmark = $null; Control = @('contoso-baseline:1.1') })) | Should -BeNullOrEmpty
        }
    }

    Context 'Frameworks of custom suites and packs' {
        BeforeEach {
            InModuleScope Maester { $__MtSession.DiscoveredFramework = $null }
        }

        AfterAll {
            InModuleScope Maester { $__MtSession.DiscoveredFramework = $null }
        }

        It 'Lists a framework that discovery read, with its facts and without Related' {
            InModuleScope Maester {
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{
                        Key = 'contoso-baseline'; Name = 'Contoso baseline'; Version = '1.2.0'; Url = 'https://contoso.com/baseline'
                        File = 'frameworks/contoso-baseline.json'; IsValid = $true
                        Requirements = @(
                            [pscustomobject]@{ Id = '1.1'; Level = 'L1'; Section = '1 Identity'; Related = @('nist-800-53-r5:AC-2') }
                            [pscustomobject]@{ Id = '2.1'; Level = 'L2'; Section = '2 Devices' }
                        )
                    })
                $row = [pscustomobject]@{ Benchmark = [pscustomobject]@{ Framework = 'contoso-baseline'; Requirement = '1.1' }; Control = @('contoso-baseline:1.1') }
                $contoso = @(Get-MtResultFramework -InputObject @($row)) | Where-Object Key -EQ 'contoso-baseline'
                $contoso.Name | Should -Be 'Contoso baseline'
                $contoso.Version | Should -Be '1.2.0'
                $contoso.Complete | Should -BeTrue
                @($contoso.Requirements.Id) | Should -Be @('1.1', '2.1')
                $first = $contoso.Requirements | Where-Object Id -EQ '1.1'
                $first.Section | Should -Be '1 Identity'
                $first.PSObject.Properties.Name | Should -Not -Contain 'Related'
            }
        }

        It 'Does not let a framework of a custom suite replace a shipped one with the same key' {
            InModuleScope Maester {
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{
                        Key = 'cis-m365'; Name = 'Not the shipped one'; Version = '0.0.1'; Url = $null
                        File = 'frameworks/cis-m365.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '1.1.1' })
                    })
                $row = [pscustomobject]@{ Benchmark = $null; Control = @('cis-m365:1.1.1') }
                $cis = @(Get-MtResultFramework -InputObject @($row) | Where-Object Key -EQ 'cis-m365')
                $cis.Count | Should -Be 1
                $cis[0].Name | Should -Not -Be 'Not the shipped one'
            }
        }

        It 'Keeps only valid frameworks that have a file' {
            InModuleScope Maester {
                Register-MtDiscoveredFramework -Framework @(
                    [pscustomobject]@{ Key = 'broken'; File = 'frameworks/broken.json'; IsValid = $false; Requirements = @() }
                    [pscustomobject]@{ Key = 'nofile'; File = $null; IsValid = $true; Requirements = @() }
                )
                @(Get-MtDiscoveredFramework) | Should -BeNullOrEmpty
            }
        }

        It 'Drops a framework that a later discovery of the run finds not valid' {
            InModuleScope Maester {
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Contoso baseline'; File = 'frameworks/contoso-baseline.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '1.1' }) })
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Contoso baseline'; File = 'frameworks/contoso-baseline.json'; IsValid = $false; Requirements = @() })
                @(Get-MtDiscoveredFramework) | Should -BeNullOrEmpty
                @(Get-MtResultFramework -InputObject @([pscustomobject]@{ Benchmark = $null; Control = @('contoso-baseline:1.1') })) | Should -BeNullOrEmpty
            }
        }

        It 'Lists neither framework when two files of the run declare the same key, and warns' {
            InModuleScope Maester {
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Contoso baseline'; File = 'pack-a/frameworks/contoso-baseline.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '1.1' }) })
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Other baseline'; File = 'pack-b/frameworks/contoso-baseline.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '9.9' }) }) -WarningVariable conflict -WarningAction SilentlyContinue
                @($conflict).Count | Should -Be 1
                "$($conflict[0])" | Should -BeLike "*'contoso-baseline'*pack-a*pack-b*"
                @(Get-MtDiscoveredFramework) | Should -BeNullOrEmpty
                @(Get-MtResultFramework -InputObject @([pscustomobject]@{ Benchmark = $null; Control = @('contoso-baseline:1.1') })) | Should -BeNullOrEmpty

                # The conflict holds for the rest of the run: a later discovery of either file does not bring the key back.
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Contoso baseline'; File = 'pack-a/frameworks/contoso-baseline.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '1.1' }) }) -WarningAction SilentlyContinue
                @(Get-MtDiscoveredFramework) | Should -BeNullOrEmpty
            }
        }

        It 'Ignores a different invalid file regardless of discovery order' -ForEach @(
            @{ InvalidFirst = $true }
            @{ InvalidFirst = $false }
        ) {
            InModuleScope Maester -Parameters @{ InvalidFirst = $InvalidFirst } {
                $invalid = [pscustomobject]@{ Key = 'contoso-baseline'; File = 'pack-broken/frameworks/contoso-baseline.json'; IsValid = $false; Requirements = @() }
                $valid = [pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Contoso baseline'; File = 'pack-valid/frameworks/contoso-baseline.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '1.1' }) }
                $warnings = @()
                $candidates = if ($InvalidFirst) { @($invalid, $valid) } else { @($valid, $invalid) }
                foreach ($candidate in $candidates) {
                    $current = $null
                    Register-MtDiscoveredFramework -Framework @($candidate) -WarningVariable current -WarningAction SilentlyContinue
                    $warnings += @($current)
                }
                $warnings | Should -BeNullOrEmpty
                $registered = @(Get-MtDiscoveredFramework)
                $registered | Should -HaveCount 1
                $registered[0].File | Should -Be 'pack-valid/frameworks/contoso-baseline.json'
            }
        }

        It 'Lets a later discovery of the same file replace the framework' {
            InModuleScope Maester {
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Contoso baseline'; Version = '1.0'; File = 'frameworks/contoso-baseline.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '1.1' }) })
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Contoso baseline'; Version = '1.1'; File = 'FRAMEWORKS/contoso-baseline.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '1.1' }) }) -WarningVariable conflict
                @($conflict) | Should -BeNullOrEmpty
                @(Get-MtDiscoveredFramework).Version | Should -Be '1.1'
            }
        }

        It 'Starts every run of Invoke-Maester without the frameworks of an earlier run' {
            InModuleScope Maester {
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{ Key = 'contoso-baseline'; Name = 'Contoso baseline'; File = 'frameworks/contoso-baseline.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = '1.1' }) })
                Clear-ModuleVariable
                @(Get-MtDiscoveredFramework) | Should -BeNullOrEmpty
            }
        }

        It 'Does not let a framework of a custom suite replace the pinned NIST SP 800-53 catalogue' {
            InModuleScope Maester {
                Register-MtDiscoveredFramework -Framework @([pscustomobject]@{
                        Key = 'nist-800-53-r5'; Name = 'Not the pinned catalogue'; Version = '0.0.1'; Url = $null
                        File = 'frameworks/nist-800-53-r5.json'; IsValid = $true; Requirements = @([pscustomobject]@{ Id = 'AC-2' })
                    })
                $row = [pscustomobject]@{ Benchmark = $null; Control = @('nist-800-53-r5:AC-2', 'nist-800-53-r5:IA-2(1)') }
                $nist = @(Get-MtResultFramework -InputObject @($row) | Where-Object Key -EQ 'nist-800-53-r5')
                $nist.Count | Should -Be 1
                $nist[0].Name | Should -Not -Be 'Not the pinned catalogue'
                $nist[0].Complete | Should -BeFalse
                @($nist[0].Requirements.Id) | Should -Be @('AC-2', 'IA-2(1)')
            }
        }

        It 'Registers the framework the index selected when two custom suites declare the same key' {
            $root = Join-Path $TestDrive 'two-suites'
            foreach ($suite in @(@{ Name = 'a-first'; Version = '1.0.0' }, @{ Name = 'b-second'; Version = '2.0.0' })) {
                $folder = Join-Path $root $suite.Name
                $null = New-Item -ItemType Directory -Path (Join-Path $folder 'frameworks') -Force
                Set-Content -LiteralPath (Join-Path $folder 'suite.json') -Encoding utf8NoBOM -Value (@{ Id = $suite.Name; Name = $suite.Name; Frameworks = @(@{ Key = 'contoso-shared' }) } | ConvertTo-Json -Depth 4)
                Set-Content -LiteralPath (Join-Path $folder 'frameworks/contoso-shared.json') -Encoding utf8NoBOM -Value (@{
                        Framework = 'contoso-shared'; Name = "Contoso shared $($suite.Version)"; Version = $suite.Version; Requirements = @(@{ Id = '1.1' })
                    } | ConvertTo-Json -Depth 4)
            }
            Set-Content -LiteralPath (Join-Path $root 'a-first/Test.CONTOSO.2001.ps1') -Encoding utf8BOM -Value @'
function Test-ContosoSharedRequirement {
    [MaesterTest(Id = 'CONTOSO.2001', Title = 'Contoso shared 1.1', Control = ('contoso-shared:1.1'))]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $true
}
'@
            Set-Content -LiteralPath (Join-Path $root 'a-first/Test.CONTOSO.2001.md') -Encoding utf8NoBOM -Value "Contoso shared 1.1.`n`n<!--- Results --->`n%TestResult%"

            $test = Get-MtTest -Path $root -WarningAction SilentlyContinue | Where-Object Id -EQ 'CONTOSO.2001'
            $registered = InModuleScope Maester { @(Get-MtDiscoveredFramework) | Where-Object Key -EQ 'contoso-shared' }
            $registered.Version | Should -Be $test.Benchmark.Version
        }

        It 'Registers the framework of a custom suite when discovery reads it, and the test gets a Benchmark' {
            $suite = Join-Path $TestDrive 'contoso'
            $null = New-Item -ItemType Directory -Path (Join-Path $suite 'frameworks') -Force
            Set-Content -LiteralPath (Join-Path $suite 'suite.json') -Encoding utf8NoBOM -Value (@{
                    Id = 'Contoso'; Name = 'Contoso'; Frameworks = @(@{ Key = 'contoso-baseline'; Version = '1.2.0' })
                } | ConvertTo-Json -Depth 4)
            Set-Content -LiteralPath (Join-Path $suite 'frameworks/contoso-baseline.json') -Encoding utf8NoBOM -Value (@{
                    Framework = 'contoso-baseline'; Name = 'Contoso baseline'; Version = '1.2.0'
                    Requirements = @(@{ Id = '1.1'; Level = 'L1'; Section = '1 Identity' })
                } | ConvertTo-Json -Depth 4)
            Set-Content -LiteralPath (Join-Path $suite 'Test.CONTOSO.1001.ps1') -Encoding utf8BOM -Value @'
function Test-ContosoBaselineIdentity {
    [MaesterTest(Id = 'CONTOSO.1001', Title = 'Contoso baseline 1.1', Control = ('contoso-baseline:1.1'))]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $true
}
'@
            Set-Content -LiteralPath (Join-Path $suite 'Test.CONTOSO.1001.md') -Encoding utf8NoBOM -Value "Contoso baseline 1.1.`n`n<!--- Results --->`n%TestResult%"

            $test = Get-MtTest -Path $suite | Where-Object Id -EQ 'CONTOSO.1001'
            $test.Benchmark.Framework | Should -Be 'contoso-baseline'
            $test.Benchmark.Section | Should -Be '1 Identity'
            InModuleScope Maester {
                $framework = @(Get-MtDiscoveredFramework) | Where-Object Key -EQ 'contoso-baseline'
                $framework.Name | Should -Be 'Contoso baseline'
            }
        }
    }
}

Describe 'Get-MtResultPack' {
    It 'Describes each pack that is not turned off, from its manifest and lock entry' {
        InModuleScope Maester {
            $set = @(
                [pscustomobject]@{ Id = 'maester.zero-trust-assessment'; Version = '0.1.0'; BuiltIn = $true; Status = 'Ready'; ReasonCode = $null; Reason = $null; Entry = $null
                    Manifest = [pscustomobject]@{ Code = 'ZTA'; Name = 'Microsoft Zero Trust Assessment'; Description = 'Runs the assessment.'; Publisher = 'maester365'; Homepage = 'https://maester.dev/docs/packs/zero-trust-assessment' } }
                [pscustomobject]@{ Id = 'contoso.baseline'; Version = $null; BuiltIn = $false; Status = 'Unavailable'; ReasonCode = 'PackUnavailable'; Reason = 'The repository is gone.'; Manifest = $null
                    Entry = [pscustomobject]@{ Version = '1.2.0'; Publisher = 'contoso'; AcceptedRisk = 'Medium' } }
                [pscustomobject]@{ Id = 'contoso.off'; Version = '1.0.0'; BuiltIn = $false; Status = 'Disabled'; ReasonCode = 'DisabledByConfig'; Reason = 'Off.'; Manifest = $null; Entry = $null }
            )
            $packs = @(Get-MtResultPack -PackSet $set)
            @($packs.Id) | Should -Be @('maester.zero-trust-assessment', 'contoso.baseline')

            $packs[0].Code | Should -Be 'ZTA'
            $packs[0].Name | Should -Be 'Microsoft Zero Trust Assessment'
            $packs[0].BuiltIn | Should -BeTrue
            $packs[0].Risk | Should -BeNullOrEmpty
            $packs[0].Status | Should -Be 'Ready'

            $packs[1].Name | Should -Be 'contoso.baseline'
            $packs[1].Version | Should -Be '1.2.0'
            $packs[1].Publisher | Should -Be 'contoso'
            $packs[1].Risk | Should -Be 'Medium'
            $packs[1].ReasonCode | Should -Be 'PackUnavailable'
            $packs[1].Navigation | Should -BeNullOrEmpty
        }
    }

    It 'Carries the pack''s menu and guide as JSON text, so the result''s depth limit never cuts them short' {
        $root = Join-Path $TestDrive 'menu-pack'
        $null = New-Item -ItemType Directory -Path $root
        '{ "Summary": "Runs the assessment.", "Run": { "Commands": [{ "Command": "Invoke-Maester -Pack ZTA" }] } }' | Set-Content -LiteralPath (Join-Path $root 'guide.json')
        InModuleScope Maester -Parameters @{ Root = $root } {
            param($Root)
            $deep = [pscustomobject]@{ Title = 'L4'; View = 'about' }
            foreach ($n in 3..1) { $deep = [pscustomobject]@{ Title = "L$n"; Items = @($deep) } }
            $manifest = [pscustomobject]@{ Code = 'ZTA'; Name = 'Zero Trust'; Guide = 'guide.json'
                Report = [pscustomobject]@{ Navigation = @([pscustomobject]@{ Title = 'Run'; View = 'guide'; Page = 'run' }, $deep) } }
            $set = @([pscustomobject]@{ Id = 'maester.zero-trust-assessment'; Version = '0.1.0'; BuiltIn = $true; Status = 'Ready'; ReasonCode = $null; Reason = $null; Entry = $null; Root = $Root; Manifest = $manifest })
            $pack = @(Get-MtResultPack -PackSet $set)[0]
            $pack.Navigation | Should -BeOfType [string]
            $menu = $pack.Navigation | ConvertFrom-Json
            $menu[1].Items[0].Items[0].Items[0].Title | Should -Be 'L4'
            ($pack.Guide | ConvertFrom-Json).Run.Commands[0].Command | Should -Be 'Invoke-Maester -Pack ZTA'
            ([pscustomobject]@{ Packs = @($pack) } | ConvertTo-Json -Depth 5 | ConvertFrom-Json).Packs[0].Navigation | Should -Be $pack.Navigation
        }
    }
}

Describe 'Get-MtPreviousResult' {
    BeforeAll {
        $script:folder = Join-Path $TestDrive 'results'
        $null = New-Item -ItemType Directory -Path $script:folder
        $write = {
            param($name, $tenant, $executedAt, $tests, $minutesAgo)
            $path = Join-Path $script:folder $name
            [pscustomobject]@{ TenantId = $tenant; ExecutedAt = $executedAt; Tests = $tests } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $path
            (Get-Item -LiteralPath $path).LastWriteTimeUtc = [datetime]::UtcNow.AddMinutes(-$minutesAgo)
            $path
        }
        $null = & $write 'TestResults-2026-10-19-090000.json' 'tenant-a' '2026-10-19T09:00:00+11:00' @(@{ Id = 'MT.1001'; Result = 'Failed' }) 30
        $null = & $write 'TestResults-2026-10-26-090000.json' 'tenant-a' '2026-10-26T09:00:00+11:00' @(@{ Id = 'MT.1001'; Result = 'Passed' }, @{ Name = 'MT.1002: Legacy row'; Result = 'Failed' }) 20
        $null = & $write 'TestResults-2026-10-27-090000.json' 'tenant-b' '2026-10-27T09:00:00+11:00' @(@{ Id = 'MT.1001'; Result = 'Failed' }) 10
        $script:current = & $write 'TestResults-2026-11-02-090000.json' 'tenant-a' '2026-11-02T09:00:00+11:00' @(@{ Id = 'MT.1001'; Result = 'Failed' }) 0
    }

    It 'Returns the newest earlier result for the tenant, skipping this run''s file and other tenants' {
        InModuleScope Maester -Parameters @{ Folder = $script:folder; Current = $script:current } {
            $previous = Get-MtPreviousResult -Folder $Folder -TenantId 'tenant-a' -Exclude $Current
            $previous.File | Should -Be 'TestResults-2026-10-26-090000.json'
            $previous.Results.'MT.1001' | Should -Be 'Passed'
            [datetimeoffset]::Parse($previous.ExecutedAt).UtcDateTime | Should -Be ([datetimeoffset]::Parse('2026-10-26T09:00:00+11:00').UtcDateTime)
        }
    }

    It 'Takes the ID of a 2.x row from its Name' {
        InModuleScope Maester -Parameters @{ Folder = $script:folder; Current = $script:current } {
            (Get-MtPreviousResult -Folder $Folder -TenantId 'tenant-a' -Exclude $Current).Results.'MT.1002' | Should -Be 'Failed'
        }
    }

    It 'Lists the counts of earlier runs for the tenant, newest first, from the start of each file' {
        InModuleScope Maester -Parameters @{ Root = $TestDrive } {
            $folder = Join-Path $Root 'history'
            $null = New-Item -ItemType Directory -Path $folder
            foreach ($day in 20, 27, 29) {
                [ordered]@{ FailedCount = $day; PassedCount = 100 - $day; TotalCount = 100; ExecutedAt = "2026-10-$($day)T09:00:00+11:00"; TenantId = 'tenant-a'; Tests = @(@{ Id = 'MT.1001'; Result = 'Failed' }) } |
                    ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $folder "TestResults-2026-10-$day.json")
            }
            [ordered]@{ FailedCount = 1; TotalCount = 1; ExecutedAt = '2026-10-30T09:00:00+11:00'; TenantId = 'tenant-b'; Tests = @() } |
                ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'TestResults-other.json')

            $previous = Get-MtPreviousResult -Folder $folder -TenantId 'tenant-a'
            $previous.File | Should -Be 'TestResults-2026-10-29.json'
            $previous.History.Count | Should -Be 3
            $previous.History[0].Failed | Should -Be 29
            $previous.History[2].Failed | Should -Be 20
            $previous.History[0].Total | Should -Be 100
            (Get-MtPreviousResult -Folder $folder -TenantId 'tenant-a' -HistoryCount 2).History.Count | Should -Be 2
        }
    }

    It 'Returns nothing for a missing folder or a tenant with no earlier result' {
        InModuleScope Maester -Parameters @{ Folder = $script:folder; Current = $script:current } {
            Get-MtPreviousResult -Folder (Join-Path $Folder 'missing') -TenantId 'tenant-a' | Should -BeNullOrEmpty
            Get-MtPreviousResult -Folder $Folder -TenantId 'tenant-c' -Exclude $Current | Should -BeNullOrEmpty
        }
    }
}

Describe 'ConvertTo-MtMaesterResult report data' {
    BeforeEach {
        InModuleScope Maester {
            $__MtSession.TestResultDetail = @{}
            $__MtSession.MaesterConfig = [PSCustomObject]@{ GlobalSettings = [PSCustomObject]@{}; TestSettings = @(); TestSettingsHash = @{} }
        }
        Mock Test-MtConnection -ModuleName Maester { $false }
    }

    It 'Adds Frameworks always, and Packs only when the run had packs' {
        InModuleScope Maester {
            $row = [pscustomobject]@{ Id = 'CIS.M365.1.1.1'; Title = 'x'; Name = 'CIS.M365.1.1.1: x'; Result = 'Passed'; Severity = 'High'; Tag = @(); Block = 'Microsoft 365'; Product = 'microsoft-365'
                Benchmark = [pscustomobject]@{ Framework = 'cis-m365'; Requirement = '1.1.1' }; Control = @('cis-m365:1.1.1'); ResultDetail = $null; Index = 0; Duration = '00:00:00.000'; Format = 'Native' }
            $without = ConvertTo-MtMaesterResult -NativeRows @($row) -SkipVersionCheck
            @($without.Frameworks.Key) | Should -Contain 'cis-m365'
            $without.PSObject.Properties.Name | Should -Not -Contain 'Packs'
            $without.PSObject.Properties.Name | Should -Not -Contain 'Previous'

            $context = [pscustomobject]@{ PackSet = @([pscustomobject]@{ Id = 'contoso.baseline'; Version = '1.0.0'; BuiltIn = $false; Status = 'Ready'; ReasonCode = $null; Reason = $null; Manifest = [pscustomobject]@{ Code = 'CNT'; Name = 'Contoso' }; Entry = $null }) }
            $with = ConvertTo-MtMaesterResult -NativeRows @($row) -SkipVersionCheck -RunContext $context
            @($with.Packs.Code) | Should -Be @('CNT')
        }
    }
}

Describe 'New-MtResultConfig' {
    It 'Says for every test whether the config set its severity' {
        InModuleScope Maester {
            $userRows = @(
                [pscustomobject]@{ Id = 'CONTOSO.1'; Severity = 'Critical' }
                [pscustomobject]@{ Id = 'MT.1024.signinRiskPolicy'; Severity = 'Medium' }
                # As written by the full export of an older report.
                [pscustomobject]@{ Id = 'MT.1001'; Enabled = $false; DefaultSeverity = 'Low' }
                [pscustomobject]@{ Id = 'MT.1059'; Severity = 'Low' }
            )
            $hash = @{}
            foreach ($userRow in $userRows) { $hash[$userRow.Id] = $userRow }
            $config = [pscustomobject]@{ GlobalSettings = [pscustomobject]@{}; TestSettings = $userRows; TestSettingsHash = $hash }
            $rows = @(
                [pscustomobject]@{ Id = 'CONTOSO.1'; ParentId = $null; Title = 'Custom'; Severity = 'Critical' }
                [pscustomobject]@{ Id = 'CONTOSO.2'; ParentId = $null; Title = 'Custom'; Severity = 'Low' }
                [pscustomobject]@{ Id = 'MT.1024.userRiskPolicy'; ParentId = 'MT.1024'; Title = 'Instance'; Severity = 'High' }
                [pscustomobject]@{ Id = 'MT.1024.signinRiskPolicy'; ParentId = 'MT.1024'; Title = 'Instance'; Severity = 'Medium' }
                [pscustomobject]@{ Id = 'MT.1059.one'; ParentId = 'MT.1059'; Title = 'Instance of a configured family'; Severity = 'Low' }
                [pscustomobject]@{ Id = 'MT.1001'; ParentId = $null; Title = 'Built-in'; Severity = 'Medium' }
            )

            $settings = @{}
            foreach ($setting in (New-MtResultConfig -RunConfig $config -Rows $rows -NativeRows $rows).TestSettings) { $settings[$setting.Id] = $setting }

            $settings['CONTOSO.1'].SeverityFromConfig | Should -BeTrue
            $settings['CONTOSO.2'].SeverityFromConfig | Should -BeFalse -Because 'the severity is the test''s own'
            $settings['MT.1024.userRiskPolicy'].SeverityFromConfig | Should -BeFalse -Because 'the severity is the instance''s own'
            $settings['MT.1024.signinRiskPolicy'].SeverityFromConfig | Should -BeTrue -Because 'the config can set the family''s default'
            $settings['MT.1059.one'].SeverityFromConfig | Should -BeTrue -Because 'an instance takes the severity set for its family'
            $settings['MT.1001'].SeverityFromConfig | Should -BeFalse
            $settings['MT.1001'].Enabled | Should -BeFalse
            $settings['MT.1001'].DefaultSeverity | Should -Be 'Medium' -Because 'the default is the test''s, not a value from the config'
        }
    }
}

Describe 'Family instance Fields' {
    It 'Writes the simple values of an instance''s Fields to its row and leaves out the rest' {
        InModuleScope Maester {
            $fields = ConvertTo-MtInstanceField @{ Pillar = @('Identity', '', $null); Category = 'Access control'; Raw = [pscustomobject]@{ Secret = 'x' }; Empty = ''; Count = 3 }
            $fields.Pillar | Should -Be @('Identity')
            $fields.Category | Should -Be 'Access control'
            $fields.Count | Should -Be '3'
            $fields.PSObject.Properties.Name | Should -Not -Contain 'Raw'
            $fields.PSObject.Properties.Name | Should -Not -Contain 'Empty'
            ConvertTo-MtInstanceField $null | Should -BeNullOrEmpty
            ConvertTo-MtInstanceField @{ Raw = @{ a = 1 } } | Should -BeNullOrEmpty
        }
    }

    It 'Carries Fields from the instance source to the row' {
        $folder = Join-Path $TestDrive 'fields'
        $null = New-Item -ItemType Directory -Path $folder
        Set-Content -LiteralPath (Join-Path $folder 'Test.CONTOSO.FIELDS.ps1') -Value @'
function Get-ContosoFieldInstance {
    [CmdletBinding()]
    param()
    [pscustomobject]@{ Id = 'a'; Fields = @{ Pillar = @('Identity'); Category = 'Access control' } }
    [pscustomobject]@{ Id = 'b' }
}

function Test-ContosoFields {
    [MaesterTest(Id = 'CONTOSO.FIELDS', Title = 'Fields fixture', InstanceSource = 'Get-ContosoFieldInstance')]
    [CmdletBinding()]
    [OutputType([bool])]
    param($Instance)
    return $true
}
'@
        Set-Content -LiteralPath (Join-Path $folder 'Test.CONTOSO.FIELDS.md') -Value 'A family whose instances carry Fields.'
        Push-Location $TestDrive
        try { $rows = @(Invoke-MtTest -Path $folder 3>$null 6>$null) } finally { Pop-Location }
        $a = $rows | Where-Object Id -EQ 'CONTOSO.FIELDS.a'
        $b = $rows | Where-Object Id -EQ 'CONTOSO.FIELDS.b'
        $a.Fields.Pillar | Should -Be @('Identity')
        $a.Fields.Category | Should -Be 'Access control'
        $b.Fields | Should -BeNullOrEmpty
    }
}

Describe 'ShimOf' {
    It 'Finds the command of a body that is one return of one Test-Mt* command, and nothing else' {
        InModuleScope Maester {
            $function = {
                param($text)
                [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$null).Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
            }
            Get-MtShimCommand -Function (& $function 'function Test-A { return Test-MtCisMfaForEveryUser }') | Should -Be 'Test-MtCisMfaForEveryUser'
            Get-MtShimCommand -Function (& $function 'function Test-A { return Test-MtCisMfaForEveryUser -Threshold 5 }') | Should -Be 'Test-MtCisMfaForEveryUser'
            Get-MtShimCommand -Function (& $function 'function Test-A { $x = 1; return Test-MtCisMfaForEveryUser }') | Should -BeNullOrEmpty
            Get-MtShimCommand -Function (& $function 'function Test-A { return Get-MgUser }') | Should -BeNullOrEmpty
            Get-MtShimCommand -Function (& $function 'function Test-A { return Test-MtA | Select-Object -First 1 }') | Should -BeNullOrEmpty
        }
    }

    It 'Names the test a built-in shim returns' {
        InModuleScope Maester {
            $tests = @(Get-MtNativeTestInventory -Path (Get-MtMaesterTestFolderPath) -Root (Get-MtMaesterTestFolderPath) -BuiltIn -WarningAction SilentlyContinue)
            ($tests | Where-Object Id -EQ 'ASD.ISM-1504').ShimOf | Should -Be 'CIS.M365.5.2.2.2'
            ($tests | Where-Object Id -EQ 'CIS.M365.5.2.2.2').ShimOf | Should -BeNullOrEmpty
        }
    }
}
