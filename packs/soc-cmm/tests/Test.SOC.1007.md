Verifies that the Microsoft Defender XDR data connector is enabled in Microsoft Sentinel with bi-directional incident synchronization active.

Connecting Microsoft Defender XDR to Microsoft Sentinel unifies endpoint, identity, email, and cloud app alerts with SIEM telemetry, preventing duplicate analyst triage and enabling unified attack disruption.

#### Remediation action

1. Open the **Microsoft Defender portal** (**System** > **Settings** > **Microsoft Sentinel**) or **Microsoft Sentinel** > **Configuration** > **Data connectors**.
2. Enable the **Microsoft Defender XDR** connector and turn on **Connect incidents & alerts** (bi-directional sync).
3. Enable Defender XDR **Automatic attack disruption** under **Settings** > **Microsoft Defender XDR** > **Automated investigation and response**.

#### Related links

* [Connect Microsoft Defender XDR data to Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/connect-microsoft-365-defender)
* [Microsoft Sentinel in the Microsoft Defender portal](https://learn.microsoft.com/unified-secops-platform/microsoft-sentinel-defender-portal)

<!--- Results --->
%TestResult%
