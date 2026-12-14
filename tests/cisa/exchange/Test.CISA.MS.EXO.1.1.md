Automatic forwarding to external domains SHALL be disabled.

Rationale: Adversaries can use automatic forwarding to gain persistent access to a victim's email. Disabling forwarding to external domains prevents this technique when the adversary is external to the organization but does not impede legitimate internal forwarding. CISA permits automatic forwarding only for specific, agency-approved remote domains.

#### How this test works

The test checks every Exchange Online remote domain. A remote domain passes when automatic forwarding is disabled, or when its domain name is an exact, case-insensitive match for an entry in the `AllowedForwardingDomains` test parameter. Any other domain that enables automatic forwarding fails.

The parameter is empty by default. To document an approved forwarding domain, add it to `maester-config.json`:

```json
{
  "TestSettings": [
    {
      "Id": "CISA.MS.EXO.1.1",
      "Parameters": {
        "AllowedForwardingDomains": [
          "service.example.com"
        ]
      }
    }
  ]
}
```

Only list specific, fully qualified domain names. Do not use `*`: the Default remote domain applies broadly and cannot be approved. If `*` is configured, the test ignores it and reports a warning. The parameter reports approved exceptions; it does not enable forwarding or change the Exchange Online configuration.

#### Remediation action

1. Sign in to the **Exchange admin center**.
2. Select **Mail flow**, then **[Remote domains](https://admin.exchange.microsoft.com/#/remotedomains)**.
3. Select **Default**.
4. Under **Email reply types**, select **Edit reply types**.
5. Clear the checkbox next to **Allow automatic forwarding**, then click **Save**.
6. Review every additional remote domain. Disable automatic forwarding unless the domain is specifically approved for operational need and acceptable risk.
7. Add each approved domain's exact name to `AllowedForwardingDomains` in `maester-config.json`.

#### Related links

* [Exchange admin center - Remote domains](https://admin.exchange.microsoft.com/#/remotedomains)
* [Remote domains in Exchange Online | Microsoft Learn](https://learn.microsoft.com/en-us/exchange/mail-flow-best-practices/remote-domains/remote-domains)
* [CISA 1 Automatic Forwarding to External Domains - MS.EXO.1.1v2](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/baselines/exo.md#msexo11v2)
* [CISA ScubaGear Rego Reference](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/Rego/EXOConfig.rego#L28)

<!--- Results --->
%TestResult%