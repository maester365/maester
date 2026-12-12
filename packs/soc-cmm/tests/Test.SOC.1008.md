Verifies that core Microsoft Defender for Cloud workload protection plans (`CloudPosture`, `Arm`, `KeyVaults`, `StorageAccounts`, and `VirtualMachines`) are set to the **Standard** tier on the subscription hosting Microsoft Sentinel.

Microsoft Defender for Cloud provides runtime threat detection for Azure control plane and workload resources, feeding high-fidelity alerts directly into Microsoft Sentinel and supporting SOC-CMM Services maturity.

#### Remediation action

1. Open the **Azure portal** and navigate to **Microsoft Defender for Cloud** > **Environment settings**.
2. Select your Azure subscription and choose **Defender plans**.
3. Enable **Defender CSPM** (`CloudPosture`), **Resource Manager** (`Arm`), **Key Vault**, **Storage**, and **Servers** (`VirtualMachines`), then click **Save**.

#### Related links

* [Enable Microsoft Defender for Cloud plans](https://learn.microsoft.com/azure/defender-for-cloud/enable-enhanced-security)

<!--- Results --->
%TestResult%
