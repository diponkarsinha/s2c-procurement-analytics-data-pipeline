# KPI definitions, Phase 1

All amounts in EUR at the monthly average rate of the order month (`core.fx_monthly`). Deleted PO lines (`LOEKZ = L`) and quarantined lines are excluded. Grain of every KPI table: month × company code. Each KPI has a check query in `sql/checks/` that recomputes it from staging, so the number can be proven without Power BI.

| KPI | Table | Definition | Formula |
|---|---|---|---|
| 01 Spend under contract | `kpi_01_spend_under_contract` | share of spend on PO lines that reference a contract valid at the order date (not deleted, not Draft, order date within start–end) | contract spend / total spend |
| 02 Maverick spend | `kpi_02_maverick_spend` | spend on lines without a valid contract although a valid contract existed for the same golden supplier and category at the order date | maverick spend / total spend |
| 03 Price variance | `kpi_03_price_variance` | on contract lines: (paid unit price − contract unit price for the material group) × quantity, both in EUR. Positive = paid more than agreed | Σ variance; variance / compared spend |
| 11 PO-to-invoice match | `kpi_11_po_invoice_match` | share of invoiced PO lines where invoice currency = PO currency, invoiced amount within 2 % of PO value, and invoiced quantity ≤ received quantity (three-way match); reversed documents excluded from MATCHED | matched lines / invoiced lines |

Unit tests for KPI 01 and KPI 11 are in `dbt/models/marts/phase1/_phase1.yml`.
