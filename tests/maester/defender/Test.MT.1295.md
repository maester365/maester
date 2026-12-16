Verifies that Microsoft Defender XDR is connected to a Microsoft Sentinel workspace with bi-directional incident synchronization enabled (`MicrosoftThreatProtection` / `MicrosoftDefenderXDR` data connector).

Synchronizing Microsoft Defender XDR incidents with Microsoft Sentinel unifies endpoint, identity, email, and cloud app detections with SIEM telemetry, preventing split triage queues and supporting unified security operations.

#### Remediation action

1. Open the **[Microsoft Defender portal](https://security.microsoft.com/sentinel/settings)** (**System** > **Settings** > **Microsoft Sentinel**) or **Microsoft Sentinel** > **Configuration** > **Data connectors**.
2. Connect your Microsoft Sentinel workspace and enable the **Microsoft Defender XDR** connector with **Connect incidents & alerts** turned on.

#### Related links

* [Connect Microsoft Defender XDR data to Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/connect-microsoft-365-defender)
* [Microsoft Sentinel in the Microsoft Defender portal](https://learn.microsoft.com/unified-secops-platform/microsoft-sentinel-defender-portal)

<!--- Results --->
%TestResult%
