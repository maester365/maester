# Corrections to the upstream ORCA module (https://github.com/cammurray/orca), which
# ./build/orca/Update-OrcaTests.ps1 applies to each file as it reads it from the clone, before it generates anything.
#
# File:    the file's path in the upstream repository, such as 'Checks/check-ORCA180.ps1' or 'orca.psm1'.
# Find:    the exact upstream text to replace. It must still be in the file: when upstream fixes or rewrites the
#          line, the generator stops and names the entry, so delete it then.
# Replace: the corrected text.
# Reason:  why we change it. Send the fix upstream too, so the entry can go.
@{
    Fixups = @(
        @{
            File    = 'Checks/check-ORCA180.ps1'
            Find    = '"https:/aka.ms/orca-atpp-docs-3"'
            Replace = '"https://aka.ms/orca-atpp-docs-3"'
            Reason  = 'Malformed link: one slash after https:.'
        }
        @{
            File    = 'Checks/check-ORCA108.ps1'
            Find    = 'If(!(Get-Command "Resolve-DnsName" -ErrorAction:SilentlyContinue))'
            Replace = 'If(!(Get-Command "Resolve-DnsName" -ErrorAction:SilentlyContinue) -and !(Get-Command "Resolve-Dns" -ErrorAction:SilentlyContinue))'
            Reason  = 'Resolve-DnsName exists only on Windows. Maester resolves DNS on macOS and Linux with Resolve-Dns from DnsClient-PS (#2861).'
        }
        @{
            File    = 'Checks/check-ORCA108.ps1'
            Find    = 'Resolve-DnsName -'
            Replace = 'Resolve-MtDnsName -'
            Reason  = 'Resolve-MtDnsName calls Resolve-DnsName on Windows and Resolve-Dns elsewhere, with the same output properties (#2861).'
        }
        @{
            File    = 'Checks/check-ORCA108.ps1'
            Find    = '"Resolve-DnsName is not found on ORCA computer and is required for DNS checks."'
            Replace = '"Resolve-DnsName is not found on ORCA computer and is required for DNS checks. On macOS and Linux, install the DnsClient-PS module."'
            Reason  = 'Name the module that provides DNS lookups outside Windows (#2861).'
        }
        @{
            File    = 'Checks/check-ORCA108_1.ps1'
            Find    = 'If(!(Get-Command "Resolve-DnsName" -ErrorAction:SilentlyContinue))'
            Replace = 'If(!(Get-Command "Resolve-DnsName" -ErrorAction:SilentlyContinue) -and !(Get-Command "Resolve-Dns" -ErrorAction:SilentlyContinue))'
            Reason  = 'Resolve-DnsName exists only on Windows. Maester resolves DNS on macOS and Linux with Resolve-Dns from DnsClient-PS (#2861).'
        }
        @{
            File    = 'Checks/check-ORCA108_1.ps1'
            Find    = 'Resolve-DnsName -'
            Replace = 'Resolve-MtDnsName -'
            Reason  = 'Resolve-MtDnsName calls Resolve-DnsName on Windows and Resolve-Dns elsewhere, with the same output properties (#2861).'
        }
        @{
            File    = 'Checks/check-ORCA108_1.ps1'
            Find    = '"Resolve-DnsName is not found on ORCA computer and is required for DNS checks."'
            Replace = '"Resolve-DnsName is not found on ORCA computer and is required for DNS checks. On macOS and Linux, install the DnsClient-PS module."'
            Reason  = 'Name the module that provides DNS lookups outside Windows (#2861).'
        }
        @{
            File    = 'Checks/check-ORCA235.ps1'
            Find    = 'If(!(Get-Command "Resolve-DnsName" -ErrorAction:SilentlyContinue))'
            Replace = 'If(!(Get-Command "Resolve-DnsName" -ErrorAction:SilentlyContinue) -and !(Get-Command "Resolve-Dns" -ErrorAction:SilentlyContinue))'
            Reason  = 'Resolve-DnsName exists only on Windows. Maester resolves DNS on macOS and Linux with Resolve-Dns from DnsClient-PS (#2861).'
        }
        @{
            File    = 'Checks/check-ORCA235.ps1'
            Find    = 'Resolve-DnsName -'
            Replace = 'Resolve-MtDnsName -'
            Reason  = 'Resolve-MtDnsName calls Resolve-DnsName on Windows and Resolve-Dns elsewhere, with the same output properties (#2861).'
        }
        @{
            File    = 'Checks/check-ORCA235.ps1'
            Find    = '"Resolve-DnsName is not found on ORCA computer and is required for DNS checks."'
            Replace = '"Resolve-DnsName is not found on ORCA computer and is required for DNS checks. On macOS and Linux, install the DnsClient-PS module."'
            Reason  = 'Name the module that provides DNS lookups outside Windows (#2861).'
        }
        @{
            File    = 'orca.psm1'
            Find    = 'if($(Get-command Get-AtpPolicyForO365 -ErrorAction:SilentlyContinue))'
            Replace = 'if(Test-MtOrcaMdoAvailable)'
            Reason  = 'Maester can read Exchange Online over REST, with no module and so no imported cmdlet to look for. Test-MtOrcaMdoAvailable asks the service when Maester reads over REST and looks for the cmdlet otherwise.'
        }
        @{
            File    = 'orca.psm1'
            Find    = 'Get-ProtectionAlert | Where-Object {$_.IsSystemRule}'
            Replace = 'Get-MtExo -Request ProtectionAlert | Where-Object {$_.IsSystemRule}'
            Reason  = 'Read through Get-MtExo, which works over REST or the module and caches for the session.'
        }
        @{
            File    = 'orca.psm1'
            Find    = 'Get-QuarantinePolicy -QuarantinePolicyType GlobalQuarantinePolicy'
            Replace = 'Get-MtExo -Request QuarantinePolicyGlobal'
            Reason  = 'Read through Get-MtExo, which works over REST or the module and caches for the session.'
        }
        @{
            File    = 'orca.psm1'
            Find    = 'Get-MxRecordReport -Domain $($d.DomainName) -ErrorAction:SilentlyContinue'
            Replace = 'Invoke-MtExoCommand -Command Get-MxRecordReport -Parameters @{ Domain = [string]$d.DomainName }'
            Reason  = 'Read through Invoke-MtExoCommand, which works over REST or the module. A failure is caught by the try around it, as before.'
        }
    )
}
