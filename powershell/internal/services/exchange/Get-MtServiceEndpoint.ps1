function Get-MtServiceEndpoint {
    <#
    .SYNOPSIS
    Returns the host of the Exchange Online or Security & Compliance admin API for an environment.

    .DESCRIPTION
    The hosts are the ones the ExchangeOnlineManagement module connects to, named by the same environment
    names as Connect-ExchangeOnline -ExchangeEnvironmentName.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance', 'Teams')]
        [string] $Service,

        [Parameter()]
        [ValidateSet('O365Default', 'O365USGovGCCHigh', 'O365USGovDoD', 'O365China')]
        [string] $Environment = 'O365Default'
    )

    $endpoints = @{
        ExchangeOnline     = @{
            O365Default      = 'https://outlook.office365.com'
            O365USGovGCCHigh = 'https://outlook.office365.us'
            O365USGovDoD     = 'https://webmail.apps.mil'
            O365China        = 'https://partner.outlook.cn'
        }
        SecurityCompliance = @{
            O365Default      = 'https://ps.compliance.protection.outlook.com'
            O365USGovGCCHigh = 'https://ps.compliance.protection.office365.us'
            O365USGovDoD     = 'https://l5.ps.compliance.protection.office365.us'
            O365China        = 'https://ps.compliance.protection.partner.outlook.cn'
        }
        # The Teams configuration API the MicrosoftTeams module calls (Skype.Policy).
        Teams              = @{
            O365Default      = 'https://api.interfaces.records.teams.microsoft.com'
            O365USGovGCCHigh = 'https://api.interfaces.records.gov.teams.microsoft.us'
            O365USGovDoD     = 'https://api.interfaces.records.dod.teams.microsoft.us'
            O365China        = 'https://api.interfaces.records.teams.microsoftonline.cn'
        }
    }
    return $endpoints[$Service][$Environment]
}
