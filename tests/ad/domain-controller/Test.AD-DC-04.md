SMB signing (also known as security signatures) is a security feature that helps prevent:

- **Man-in-the-middle attacks**: Attackers cannot modify SMB packets in transit
- **Session hijacking**: Ensures the integrity of SMB sessions
- **Replay attacks**: Prevents attackers from replaying captured SMB traffic

Without SMB signing, an attacker on the network could intercept and modify SMB traffic between clients and domain controllers.

#### Control Type

**Preventive**

#### Security Recommendation

**Enable SMB signing on all domain controllers.**

To enable SMB signing:
```powershell
#### Check current status
Get-SmbServerConfiguration | Select-Object EnableSecuritySignature, RequireSecuritySignature

#### Enable SMB signing
Set-SmbServerConfiguration -EnableSecuritySignature $true -RequireSecuritySignature $true -Force
```

You can also enforce SMB signing through Group Policy:
- Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > Security Options
- "Microsoft network server: Digitally sign communications (always)" = Enabled

#### How the Test Works

This test queries the SMB server configuration on each domain controller and passes when every DC requires SMB signing (`RequireSecuritySignature`). SMB 2 and later ignore `EnableSecuritySignature` and sign a session only when the client or the server requires it, so that setting is not read. It reports:
- Number of DCs with signing required
- Number of DCs without signing required, and their names
- Names of DCs whose SMB configuration could not be read; when every DC that was read requires signing, the result asks for a manual review of those DCs instead of passing

#### Related Tests

- `Test-MtAdDcSmbv1EnabledCount` - SMBv1 protocol status
- `Test-MtAdDcSmbv311EnabledCount` - SMBv3.1.1 protocol status

<!--- Results --->
%TestResult%
