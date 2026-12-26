function Get-MtAuthBroker {
    <#
    .SYNOPSIS
    Returns Maester's token broker type (Maester.Auth.MtTokenBroker), loading it and its MSAL into a load
    context of their own the first time.

    .DESCRIPTION
    The Graph, Exchange Online, Teams and Az modules each load their own version of MSAL. Maester's sign-in
    loads lib/auth/Maester.Auth.dll and the MSAL beside it into a separate AssemblyLoadContext, so whichever
    of those modules is loaded, before or after, each uses its own copy. The broker's methods take and return
    only .NET types, so they can be called across the boundary.
    #>
    [CmdletBinding()]
    [OutputType([type])]
    param()

    if ($__MtSession.AuthBroker) { return $__MtSession.AuthBroker }

    $folder = Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'lib/auth'
    $context = [System.Runtime.Loader.AssemblyLoadContext]::new('Maester.Auth', $false)
    # Dependencies first: an assembly already loaded into this context answers the broker's references to
    # it, so nothing is looked up in the default context.
    foreach ($name in 'System.Formats.Asn1', 'Microsoft.Bcl.Cryptography', 'Microsoft.IdentityModel.Abstractions', 'Microsoft.Identity.Client', 'Maester.Auth') {
        $assembly = $context.LoadFromAssemblyPath((Join-Path $folder "$name.dll"))
    }
    $broker = $assembly.GetType('Maester.Auth.MtTokenBroker', $true)
    $__MtSession.AuthBroker = $broker
    return $broker
}
