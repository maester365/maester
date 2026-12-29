An agency should receive both aggregate and failure reports for its accepted domains. These reports help the agency investigate email that fails DMARC checks.

#### How this test works

* By default, the test runs when Exchange Online lists at least one accepted `.gov` domain. Set `AllDomains` to `true` in the test configuration to run it without a `.gov` domain. Once the check applies, it evaluates all accepted domains except the coexistence domain.
* The test follows the same DNS tree walk as CISA.MS.EXO.4.3. If an applicable parent record is used after a DNS error, the table identifies the parent and the failed lookup.
* For each domain, the applicable record needs at least one email address other than `reports@dmarc.cyber.dhs.gov` in `rua` and at least one email address in `ruf`. An external reporting provider is acceptable. The test checks the published addresses. It cannot verify delivery or ownership.
* CISA.MS.EXO.4.3 checks for the CISA aggregate address separately. ScubaGear 2.0.0 counts addresses in 4.4, so a single agency address without CISA falls short there. This check accepts that address and rejects duplicate copies of the CISA mailbox alone.

#### Remediation action

1. Review the [accepted domains](https://admin.exchange.microsoft.com/#/accepteddomains) and the **Found at** column. Check the effect on subdomains before editing a shared parent record.
2. Use reporting addresses approved by your organization. Failure reports can contain sensitive message data. Only Federal Civilian Executive Branch agencies subject to the CISA requirement should send reports to CISA.
3. Add an aggregate contact and a failure contact to the applicable DMARC TXT record. For example, use `rua=mailto:aggregate@example.gov; ruf=mailto:failure@example.gov` with your own addresses.
4. After DNS propagation, verify both agency contacts in the applicable TXT record and run the test again. Review CISA.MS.EXO.4.3 separately if the federal reporting requirement applies.

#### Related links

* [CISA SCuBA MS.EXO.4.4v1 instructions](https://github.com/cisagov/ScubaGear/blob/v2.0.0/PowerShell/ScubaGear/baselines/exo.md#msexo44v1-instructions)
* [ScubaGear 2.0.0 Exchange Online checks](https://github.com/cisagov/ScubaGear/blob/v2.0.0/PowerShell/ScubaGear/Rego/EXOConfig.rego#L347-L400)
* [Use DMARC to validate email](https://learn.microsoft.com/defender-office-365/email-authentication-dmarc-configure)

<!--- Results --->
%TestResult%
