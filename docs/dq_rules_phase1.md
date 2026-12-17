# Data quality rules, Phase 1

Every rule comes from the profile (`docs/data_profile_phase1.md`); the last column is the number of rows that break it in the initial delivery.

Three layers, each catching a different problem:

1. **Delivery checks (ADF `pl_ingest_files`):** the file exists and has the size promised in `_SUCCESS`. Failing files go to `quarantine/` with `reason.json` (`MISSING_FILE`, `SIZE_MISMATCH`).
2. **Contract checks (`contracts/`, `scripts/validate_contracts.py`):** columns, types, required values, allowed codes, unique key. A broken contract is always an **error**.
3. **Business rules (dbt, below):** the file is well formed, but a row makes no business sense.

Severity:
- **warn:** the row is kept and flagged (`dq_flags` column). The result is counted in `AUDIT.DQ_RESULTS`.
- **error:** the row is moved to a quarantine table (`<model>_quarantine`) with `rule_id` and `reason`, and is left out of the marts. The result goes to `AUDIT.DQ_RESULTS`.

Every dbt test writes one row to `AUDIT.DQ_RESULTS` per run: `run_id, rule_id, model, severity, failed_rows, reason, checked_at` (MERGE on `run_id, rule_id`, so a re-run does not duplicate it).

| rule_id | table | rule | severity | why this severity | action | rows now |
|---|---|---|---|---|---|---|
| POI_NETWR_CALC | po_items | NETWR = MENGE × NETPR / PEINH (tolerance 0.05) | warn | value from SAP is the legal amount; a mismatch is a pricing question, not broken data | flag; keep NETWR as spend | 4 |
| POI_DELETED | po_items | LOEKZ = 'L' (deleted line) | warn | deleted lines are valid history but not spend | flag; excluded from `fct_spend` by filter | 20 |
| POI_SUPPLIER_EXISTS | po_items | LIFNR exists in suppliers | error | spend without a supplier cannot be attributed | quarantine | 0 |
| POI_CATEGORY_MAPPED | po_items | MATKL maps to a category (`sap_material_group`) | warn | spend is real; only the category is unknown | flag; category = 'Unmapped' | 3 |
| POI_COST_CENTER_EXISTS | po_items | KOSTL exists in cost_centers (when set) | warn | spend is real; reporting by cost centre shows 'Unknown' | flag | 0 |
| POI_FX_AVAILABLE | po_items | non-EUR line has an FX rate for its order month | warn | EUR amount uses the latest earlier month's rate instead | flag; fallback rate | 14 |
| POI_QTY_POSITIVE | po_items | MENGE > 0 | error | a zero or negative order line is not a valid PO | quarantine | 0 |
| INV_PO_EXISTS | invoices | EBELN exists in po_items (when set) | warn | invoice is real money; PO may arrive in a later delivery (late data) | flag; re-checked each run | 5 |
| INV_SUPPLIER_EXISTS | invoices | LIFNR exists in suppliers | error | payment without a supplier cannot be attributed | quarantine | 0 |
| INV_CREDIT_NOTE_SIGN | invoices | SHKZG = 'H' is stored as a negative amount | – (transformation) | credit notes reduce spend | staging sets the sign | 20 |
| INV_REVERSED | invoices | STBLG set (document reversed) | warn | the reversal posting cancels it; counting both would double | flag; excluded from match KPIs | 5 |
| INV_POSTING_AFTER_DOC | invoices | BUDAT ≥ BLDAT | warn | timing only | flag | 0 |
| SUP_VAT_PRESENT | suppliers | STCEG not empty | error | the golden supplier record matches on VAT | quarantine | 0 |
| SUP_VAT_SHARED | suppliers | one VAT on several LIFNR | warn | expected duplicates in SAP; `dim_supplier` merges them into one golden record | flag; golden record by VAT | 8 |
| SUP_BLOCKED | suppliers | SPERR = 'X' | warn | spend with a blocked supplier is a compliance signal, not bad data | flag; shown in KPIs | 6 |
| FX_RATE_POSITIVE | fx_rates | rate > 0 | error | a zero rate would wipe out spend | quarantine | 0 |
| CC_VALID_RANGE | cost_centers | valid_from ≤ valid_to | error | an impossible validity breaks the date join | quarantine | 0 |
| ARC_DATES_ORDER | contracts | endDate ≥ startDate | error | an impossible term breaks "spend under contract" | quarantine | 3 |
| ARC_SUPPLIER_MATCH | contracts | supplierVat found in SAP suppliers | warn | contract is valid; spend under contract cannot be linked until the supplier exists | flag | 4 |
| ARC_AUTORENEW_STYLE | contracts | autoRenew in Y/N (source also sends True/False/'true') | warn | same meaning, different style; staging maps all to one boolean | flag; normalise | 174 |
| ARC_CATEGORY_EXISTS | contracts | categoryId exists in categories | error | contract coverage by category would be wrong | quarantine | 0 |
| ALL_FRESHNESS | every source | a new delivery within its freshness (daily: warn after 26 h, error after 50 h) | warn / error | late data is first a warning, then a stop | dbt source freshness | – |

How a rule is built in dbt (Step 8): a generic or singular test named after `rule_id`, with `severity` from this table and `store_failures: true`. Error rules also run as a filter in the intermediate model, so failing rows go to `<model>_quarantine` instead of the marts. The test on the staging model then records the count as a warning (the run goes on), and a second test with severity error checks the cleaned model, where it must find nothing. Built so far for PO lines (`int_po_lines__checked` → `po_lines_quarantine`) and contracts (`int_contracts__checked` → `contracts_quarantine`); the other error rules (SUP_VAT_PRESENT, FX_RATE_POSITIVE, CC_VALID_RANGE, INV_SUPPLIER_EXISTS) still stop the run until their quarantine is built.
