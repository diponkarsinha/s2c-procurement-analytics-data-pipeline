# KPI definitions, Phase 1

All amounts in EUR at the monthly average rate of the order month (`core.fx_monthly`). Deleted PO lines (`LOEKZ = L`) and quarantined lines are excluded. Grain of every KPI table: month × company code. Each KPI has a check query in `sql/checks/` that recomputes it from staging, so the number can be proven without Power BI.

| KPI | Table | Definition | Formula |
|---|---|---|---|
| 01 Spend under contract | `kpi_01_spend_under_contract` | share of spend on PO lines that reference a contract valid at the order date (not deleted, not Draft, order date within start–end) | contract spend / total spend |
| 02 Maverick spend | `kpi_02_maverick_spend` | spend on lines without a valid contract although a valid contract existed for the same golden supplier and category at the order date | maverick spend / total spend |
| 03 Price variance | `kpi_03_price_variance` | on contract lines: (paid unit price − contract unit price for the material group) × quantity, both in EUR. Positive = paid more than agreed | Σ variance; variance / compared spend |
| 11 PO-to-invoice match | `kpi_11_po_invoice_match` | share of invoiced PO lines where invoice currency = PO currency, invoiced amount within 2 % of PO value, and invoiced quantity ≤ received quantity (three-way match); reversed documents excluded from MATCHED | matched lines / invoiced lines |

Unit tests for KPI 01 and KPI 11 are in `dbt/models/marts/phase1/_phase1.yml`.

# KPI definitions, Phase 2

Source: Ariba sourcing events (with nested bids), sourcing requests and contract approvals. Day counts use calendar days. Each KPI has a check query in `sql/checks/` that recomputes it from the RAW JSON or CSV, not from dbt models, and `scripts/kpi_checks.py` compares the two.

| KPI | Table | Grain | Definition | Formula |
|---|---|---|---|---|
| 04 Sourcing cycle time | `mart_phase2.kpi_04_sourcing_cycle_time` | award month × category | days from event open to award, awarded events only | avg and median of `datediff(day, opened_at, awarded_at)` |
| 05 Competition | `mart_phase2.kpi_05_competition` | award month × category | distinct suppliers that bid on an awarded event; single-bid events have exactly one bidder | avg bidders per event; single-bid events / awarded events |
| 08 Request-to-PO | `mart_phase2.kpi_08_request_to_po` | request month × category | days from request creation to the first non-deleted PO line on the contract that came out of the request (request → event → contract → PO) | requests with a PO / requests; avg and median days, over requests that reached a PO |
| 10 Approval lead time | `mart_phase2.kpi_10_approval_lead_time` | month of the final approval | days from the first to the last `Approved` step of a contract, measured in hours / 24 | avg and median lead days; avg steps per contract |

Choices to sign off:
- KPI 04 starts at **open**, not at creation: draft time is not sourcing time.
- KPI 05 counts **distinct suppliers**, not bids: three rounds by one supplier is still no competition.
- KPI 08 links a request to a PO only through its contract. POs on other contracts for the same category do not count.
- KPI 10 ignores rejected steps. A contract that was rejected and then approved is measured from its first approval.

Unit tests for all four are in `dbt/models/marts/phase2/_phase2.yml`.

# KPI definitions, Phase 3

| KPI | Table | Grain | Definition | Formula |
|---|---|---|---|---|
| 06 Savings | `mart_phase3.kpi_06_savings` | savings month × category | savings from the tracker, and the part validated by Finance; the category comes from the linked sourcing event | reported Σ savings; validated Σ savings where validated; validated savings / baseline |
| 07 Spend at risk | `mart_phase3.kpi_07_spend_at_risk` | order month × company code | spend (EUR, not deleted) with suppliers that are **high risk today**: financial risk ≥ 7, EcoVadis score < 45, or a `HIGH` risk event in `STREAM.RISK_CURRENT` | high-risk spend / total spend |
| 09 ESG coverage | `mart_phase3.kpi_09_esg_coverage` | order month × company code | spend with suppliers whose ESG assessment was valid on the order date (assessed date to next review due) | covered spend / total spend; spend-weighted EcoVadis score of the covered spend |

Values in dev on 2026-12-17: spend at risk 39.4 % (80 of 200 golden suppliers high risk), ESG coverage 55.0 %, savings 6.28 M EUR reported of which 4.65 M validated.

Choices to sign off:
- KPI 07 uses **today's** risk for every month ("how exposed is our spend now"), not the risk at the order date. The other reading needs risk history, which is kept (`STREAM.RISK_EVENTS`, later Iceberg) if wanted.
- The thresholds 7 and 45 are dbt vars (`high_financial_risk`, `low_ecovadis_score`), so the business can change them without a code change.
- KPI 06 counts a savings entry without a matching sourcing event under an empty category, not dropped.

Check queries: `sql/checks/kpi_06_savings.sql`, `kpi_07_spend_at_risk.sql`, `kpi_09_esg_coverage.sql`. Unit tests: `dbt/models/marts/phase3/_phase3.yml`.
