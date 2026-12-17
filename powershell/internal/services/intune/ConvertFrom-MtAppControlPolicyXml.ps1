function ConvertFrom-MtAppControlPolicyXml {
    <#
    .SYNOPSIS
    Reads the policy type and rule options of an App Control for Business policy XML.

    .DESCRIPTION
    An Intune App Control for Business policy set to XML upload carries the policy in the
    device_vendor_msft_policy_config_applicationcontrolv2_xmlupload setting. Audit mode, managed installer and
    Intelligent Security Graph authorization are then rule options of that XML, not Intune settings: the policy
    runs in audit mode while the Enabled:Audit Mode option is present, and in enforce mode once it is removed.

    The payload is read as XML text, as Intune returns it. DTD processing and external resolution are turned
    off. Returns IsValid = $false when the payload cannot be read as an App Control policy (no SiPolicy root).

    .EXAMPLE
    ConvertFrom-MtAppControlPolicyXml -Xml $payload

    Returns IsValid, PolicyType, AuditMode, ManagedInstaller and IntelligentSecurityGraph for the policy.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The XML payload of the policy, as text.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Xml
    )

    $invalid = [pscustomobject]@{ IsValid = $false; PolicyType = $null; AuditMode = $false; ManagedInstaller = $false; IntelligentSecurityGraph = $false }
    if ([string]::IsNullOrWhiteSpace($Xml)) { return $invalid }

    $text = $Xml.Trim()

    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $document = [Xml.XmlDocument]::new()
    $document.XmlResolver = $null
    try {
        $reader = [Xml.XmlReader]::Create([IO.StringReader]::new($text), $settings)
        try { $document.Load($reader) } finally { $reader.Dispose() }
    } catch {
        return $invalid
    }

    $root = $document.DocumentElement
    if ($null -eq $root -or $root.LocalName -ne 'SiPolicy') { return $invalid }

    $options = @($document.SelectNodes("//*[local-name()='Rules']/*[local-name()='Rule']/*[local-name()='Option']") | ForEach-Object { $_.InnerText.Trim() })
    [pscustomobject]@{
        IsValid                  = $true
        PolicyType               = [string]$root.GetAttribute('PolicyType')
        AuditMode                = $options -contains 'Enabled:Audit Mode'
        ManagedInstaller         = $options -contains 'Enabled:Managed Installer'
        IntelligentSecurityGraph = $options -contains 'Enabled:Intelligent Security Graph Authorization'
    }
}
