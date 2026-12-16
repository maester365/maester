The DMARC message rejection option SHALL be p=reject.

Rationale: Of the three policy options (`none`, `quarantine`, and `reject`), `reject` provides the strongest protection. BOD 18-01 requires the `reject` policy for Federal Civilian Executive Branch departments and agencies.

#### How this test works

This test applies the same domain scope and DMARC discovery behavior as CISA ScubaGear:

* It evaluates every Exchange Online accepted domain except the coexistence domain (`*.mail.onmicrosoft.com`), which Microsoft manages.
* It uses the RFC 9989 DNS tree walk. A record at the accepted domain takes precedence; otherwise Maester checks parent domains and uses the applicable record it finds.
* A domain passes only when the applicable record has an actual `p=reject` tag. A subdomain policy (`sp=reject`) does not satisfy the requirement.
* Missing, ambiguous, invalid, or non-reject records fail. If no DNS resolver is available, the test is skipped.

The `Strict` parameter is retained for configuration compatibility and no longer changes the scope.

#### Remediation action

1. Open [Exchange admin center - Accepted domains](https://admin.exchange.microsoft.com/#/accepteddomains) and identify each failing domain.
2. In the result table, note the **Found at** domain. Open that domain's DNS zone with your DNS provider. For an initial `*.onmicrosoft.com` domain, use the [Microsoft 365 DMARC setup process](https://learn.microsoft.com/defender-office-365/email-authentication-dmarc-configure#use-the-microsoft-365-admin-center-to-add-dmarc-txt-records-for-onmicrosoftcom-domains-in-microsoft-365).
3. Add or update the TXT record at `_dmarc.<domain>`. Set the DMARC policy tag to `p=reject`, for example `v=DMARC1; p=reject; pct=100; rua=mailto:dmarc-reports@example.com`.
4. Wait for DNS propagation, then verify the published record with `Resolve-DnsName _dmarc.<domain> -Type TXT` or an equivalent DNS tool.

#### Related links

* [Exchange admin center - Accepted domains](https://admin.exchange.microsoft.com/#/accepteddomains)
* [CISA 4 Domain-Based Message Authentication, Reporting, and Conformance (DMARC) - MS.EXO.4.2v1](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/baselines/exo.md#msexo42v1)
* [Microsoft: Use DMARC to validate email](https://learn.microsoft.com/defender-office-365/email-authentication-dmarc-configure)
* [CISA ScubaGear Rego reference](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/Rego/EXOConfig.rego)

<!--- Results --->
%TestResult%