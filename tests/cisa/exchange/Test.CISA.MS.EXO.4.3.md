The DMARC point of contact for aggregate reports SHALL include `reports@dmarc.cyber.dhs.gov`.

Rationale: Email spoofing attempts are not inherently visible to domain owners. DMARC aggregate reports provide visibility into those attempts. Including `reports@dmarc.cyber.dhs.gov` gives CISA insight and is required by BOD 18-01 for Federal Civilian Executive Branch departments and agencies.

**Only FCEB departments and agencies should include this address in their DMARC record.**

For other organizations, use a managed DMARC reporting service or an internal reporting address that aligns with your data-handling policy.

#### How this test works

* Tenants without an accepted `.gov` domain are skipped by default because this policy is limited to FCEB agencies. Set `AllDomains` to `true` in test configuration, or use the legacy `-Force` command alias, only when the organization is required to send reports to CISA.
* Once applicable, the test evaluates every accepted domain except the coexistence domain (`*.mail.onmicrosoft.com`).
* It uses the RFC 9989 DNS tree walk and checks the `rua` field of the applicable record for the actual CISA aggregate-report URI.
* A CISA address in `ruf` or in a different domain's record does not satisfy the requirement.

The `Strict` parameter is retained for configuration compatibility and no longer changes the scope.

#### Remediation action

1. Open [Exchange admin center - Accepted domains](https://admin.exchange.microsoft.com/#/accepteddomains) and identify each failing domain.
2. In the result table, note the **Found at** domain. Open that domain's DNS zone with your DNS provider.
3. In the TXT record at `_dmarc.<domain>`, add or update the `rua` tag to include `mailto:reports@dmarc.cyber.dhs.gov`. Separate multiple aggregate-report addresses with commas, for example `rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:dmarc-reports@example.gov`.
4. Wait for DNS propagation, then verify the result with `Resolve-DnsName _dmarc.<domain> -Type TXT` or an equivalent DNS tool.

#### Related links

* [Exchange admin center - Accepted domains](https://admin.exchange.microsoft.com/#/accepteddomains)
* [CISA 4 Domain-Based Message Authentication, Reporting, and Conformance (DMARC) - MS.EXO.4.3v1](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/baselines/exo.md#msexo43v1)
* [Microsoft: Use DMARC to validate email](https://learn.microsoft.com/defender-office-365/email-authentication-dmarc-configure)
* [CISA ScubaGear Rego reference](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/Rego/EXOConfig.rego)

<!--- Results --->
%TestResult%