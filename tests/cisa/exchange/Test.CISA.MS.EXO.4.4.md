An agency should receive both aggregate and failure reports for its accepted domains. These reports help the agency investigate email that fails DMARC checks.

#### How this test works

* By default, the test runs when Exchange Online lists at least one accepted `.gov` domain. Set `AllDomains` to `true` in the test configuration to run it without a `.gov` domain. Once the check applies, it evaluates all accepted domains except the coexistence domain.
* The test follows the same DNS tree walk as CISA.MS.EXO.4.3. If an applicable parent record is used after a DNS error, the table identifies the parent and the failed lookup.
* For each domain, the applicable record needs `reports@dmarc.cyber.dhs.gov` and at least one other email address in `rua`, plus at least one email address in `ruf`. An external reporting provider is acceptable. The test checks the published addresses. It cannot verify delivery or ownership.
* CISA.MS.EXO.4.3 checks only the CISA aggregate address. ScubaGear 2.0.0 counts addresses in 4.4 and relies on 4.3 to check the CISA address. This test checks the addresses together as specified in the 4.4 instructions, so duplicate copies of the CISA address cannot satisfy the agency contact requirement.

#### Remediation action

1. Review the [accepted domains](https://admin.exchange.microsoft.com/#/accepteddomains) and the **Found at** column. Check the effect on subdomains before editing a shared parent record.
2. Use reporting addresses approved by your organization. Failure reports can contain sensitive message data. Only Federal Civilian Executive Branch agencies subject to the CISA requirement should send reports to CISA.
3. For an agency subject to the requirement, include both aggregate contacts and an approved failure contact in the applicable DMARC TXT record. For example, use `rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:aggregate@example.gov; ruf=mailto:failure@example.gov` with your own addresses.
4. After DNS propagation, verify the TXT record at `_dmarc.<domain>` and run the test again.

#### Related links

* [CISA SCuBA MS.EXO.4.4v1 instructions](https://github.com/cisagov/ScubaGear/blob/v2.0.0/PowerShell/ScubaGear/baselines/exo.md#msexo44v1-instructions)
* [ScubaGear 2.0.0 Exchange Online checks](https://github.com/cisagov/ScubaGear/blob/v2.0.0/PowerShell/ScubaGear/Rego/EXOConfig.rego#L347-L400)
* [Use DMARC to validate email](https://learn.microsoft.com/defender-office-365/email-authentication-dmarc-configure)

<!--- Results --->
%TestResult%
