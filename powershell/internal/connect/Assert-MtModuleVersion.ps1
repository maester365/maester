function Assert-MtModuleVersion {
    <#
    .SYNOPSIS
        Throws when the module that provides a command is older than a cloud needs.

    .DESCRIPTION
        Older versions of a service's module reject the name of a newer cloud with a parameter error that does not
        say what to do. Connect-Maester calls this first, so the user is told which module to update.

        It checks the version PowerShell would run: the loaded one, or the newest installed one when none is loaded.
        A command that is missing, or that another module provides, is not checked; the connect step reports a
        missing module.

    .EXAMPLE
        Assert-MtModuleVersion -Command Connect-ExchangeOnline -Module ExchangeOnlineManagement -MinimumVersion 3.11.1 -Cloud Bleu

        Throws when the Exchange Online module is older than 3.11.1.
    #>
    [CmdletBinding()]
    param(
        # The command that the connect step is about to run.
        [Parameter(Mandatory)]
        [string] $Command,

        # The module that must provide the command.
        [Parameter(Mandatory)]
        [string] $Module,

        # The first version of the module that supports the cloud.
        [Parameter(Mandatory)]
        [version] $MinimumVersion,

        # The name of the cloud, for the message.
        [Parameter(Mandatory)]
        [string] $Cloud
    )

    $source = (Get-Command -Name $Command -ErrorAction SilentlyContinue | Select-Object -First 1).Module
    if ($source.Name -eq $Module -and $source.Version -lt $MinimumVersion) {
        # The connection summary shows at most 110 characters.
        throw "$Cloud needs $Module $MinimumVersion or later, not $($source.Version). Update it, then restart PowerShell."
    }
}
