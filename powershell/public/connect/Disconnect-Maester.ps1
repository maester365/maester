function Disconnect-Maester {
   <#
    .Synopsis
    Disconnects the services connected through Connect-Maester.

    .Description
    Use this cmdlet to sign out of the services connected through Connect-Maester.
    It also clears Maester Active Directory and GitHub session state, and disconnects the services of Maester Pack connectors. Use
    Disconnect-MtGraph when you only want to disconnect Microsoft Graph.

    .Example
    Disconnect-MtGraph

    .Example
    Disconnect-Maester

    .Example
    Disconnect-MtMaester

    .LINK
    https://maester.dev/docs/commands/Disconnect-Maester
    #>
   [Alias("Disconnect-MtMaester")]
   [CmdletBinding()]
   param()

   end {
      function Remove-ConnectedService ([string[]] $ServiceName) {
         $__MtSession.Connections = @($__MtSession.Connections | Where-Object { $_ -notin $ServiceName })
      }

      Disconnect-MtGraph

      if ($__MtSession.Connections -contains "Azure" -or $__MtSession.Connections -contains "Dataverse") {
         Write-Verbose -Message "Disconnecting from Microsoft Azure."
         try {
            Disconnect-AzAccount -ErrorAction Stop | Out-Null
            Remove-ConnectedService 'Azure', 'Dataverse'
         } catch {
            Write-Verbose "Disconnect-AzAccount encountered an error: $($_.Exception.Message)"
         }
      }

      if ($__MtSession.Connections -contains "ExchangeOnline" -or $__MtSession.Connections -contains "SecurityCompliance") {
         Write-Verbose -Message "Disconnecting from Microsoft Exchange Online."
         try {
            # Without -Confirm:$false the command asks for confirmation, which hangs an unattended run.
            Disconnect-ExchangeOnline -Confirm:$false -ErrorAction Stop
            Remove-ConnectedService 'ExchangeOnline', 'SecurityCompliance'
         } catch {
            Write-Warning "Disconnect-ExchangeOnline encountered an error: $($_.Exception.Message)"
         }
      }
      if ($__MtSession.Connections -contains "SharePointOnline") {
         Write-Verbose -Message "Disconnecting from SharePoint Online (PnP)."
         try {
            Disconnect-PnPOnline -ErrorAction Stop
            Remove-ConnectedService 'SharePointOnline'
         } catch {
            Write-Verbose "Disconnect-PnPOnline encountered an error: $($_.Exception.Message)"
         }
         $__MtSession.SpoCache = @{}
      }

      if ($__MtSession.Connections -contains "Teams") {
         Write-Verbose -Message "Disconnecting from Microsoft Teams."
         try {
            Disconnect-MicrosoftTeams -ErrorAction Stop
            Remove-ConnectedService 'Teams'
         } catch {
            Write-Warning "Disconnect-MicrosoftTeams encountered an error: $($_.Exception.Message)"
         }
      }

      $__MtSession.TeamsCache = @{}
      $__MtSession.ServiceTokens = @{}
      $__MtSession.ServiceCache = @{}
      # Forget the accounts and tokens of Maester's own sign-in (Connect-Maester -UseRest).
      if ($__MtSession.AuthBroker) { $__MtSession.AuthBroker::Clear() }
      $__MtSession.TeamsUnifiedSettingsAccessToken = $null
      $__MtSession.TeamsUnifiedSettingsTenantId = $null
      $__MtSession.TeamsEnvironmentName = $null
      $__MtSession.PowerPlatformConnection = $null
      $__MtSession.PowerPlatformCache = @{}
      $__MtSession.FabricConnection = $null
      $__MtSession.FabricCache = @{}

      # Clean up a loaded ADOPS session without importing an optional module just to disconnect it.
      try {
         if (Get-Module -Name ADOPS) {
            Write-Verbose -Message 'Disconnecting from Azure DevOps.'
            Disconnect-ADOPS -ErrorAction Stop
         }
         Remove-ConnectedService 'AzureDevOps'
      } catch {
         Write-Warning "Disconnect-ADOPS encountered an error: $($_.Exception.Message)"
      } finally {
         $__MtSession.AzureDevOpsConnectionCache = 'NotConnected'
      }

      if ($null -ne $__MtSession.ADConnection) {
          Write-Verbose -Message "Clearing Active Directory connection data."
          $__MtSession.ADConnection = $null
          $__MtSession.ADCredential = $null
          Clear-MtADCache
      }

      Remove-ConnectedService 'ActiveDirectory'

      Write-Verbose -Message "Disconnecting from GitHub."
      Disconnect-MtGitHub

      # A pack can manage its own connection without saving state in Maester.
      $services = (Get-MtServiceRegistry).Services
      $remaining = @($__MtSession.PackConnections.psbase.Keys)
      foreach ($name in $__MtSession.Connections) {
         if ($name -notin $remaining) { $remaining += $name }
      }
      foreach ($name in $remaining) {
         if (-not $services.ContainsKey($name)) {
            # No installed pack can retry this disconnect.
            Remove-ConnectedService $name
            continue
         }
         if (-not $services[$name].ContainsKey('Pack')) { continue }

         Write-Verbose -Message "Disconnecting from $name."
         try {
            $null = Invoke-MtPackConnector -Service $name -Function Disconnect -ErrorAction Stop
            Remove-ConnectedService $name
         } catch {
            # Keep only the name for a retry. The error may contain secrets.
            if ($name -notin $__MtSession.Connections) { $__MtSession.Connections += $name }
            Write-Warning "The connector of $name failed to disconnect."
         }
      }

      # A previous connection may have populated the Exchange cache even if the current service list omits it.
      Clear-MtExoCache

      $__MtSession.ConnectionSummary = @()
   }

   clean {
      # Drop pack tokens even if an earlier disconnect or a warning stops the command.
      $__MtSession.PackConnections = @{}
   }
}
