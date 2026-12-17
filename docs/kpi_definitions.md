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
