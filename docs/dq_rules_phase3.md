# Data quality rules, Phase 3

Same layers and severities as Phase 1 (`docs/dq_rules_phase1.md`). Every dbt test writes its result to `AUDIT.DQ_RESULTS`.

Phase 3 has three new inputs, and each is checked where it enters:

1. **Savings tracker (Excel, kept by hand).** The Airflow task `convert_excel` (`scripts/convert_savings_excel.py`) only types the sheet; it does not judge. It finds the header row by `Savings ID`, drops blank and `TOTAL` rows, and reads dates as real dates or as `dd/mm/yyyy` text. A row it cannot type (no id, a date or amount that does not parse) goes to `quarantine/reference/savings_tracker/<day>/<file>_rejected.json` with a reason, and never reaches `raw/`. Business rules run in dbt.
2. **ESG and risk scores (weekly JSON).** Landed whole as VARIANT and typed in `stg_risk__esg_scores`; the newest file wins per VAT.
3. **Risk events (stream).** The Snowpark procedure `merge_risk_events()` maps payload v1, v2 and v3 to one shape. An event older than what `RISK_CURRENT` already holds is kept in history but never overwrites the current row, and a resent event (same event id) is inserted once.

| rule_id | table | rule | severity | why this severity | action | rows now (dev) |
|---|---|---|---|---|---|---|
| (converter) | savings tracker | row can be typed: id, dates, amounts | error | an untyped row cannot be loaded at all | row to quarantine JSON with reason; the rest of the sheet loads | 0 rejected, 2 skipped (blank / TOTAL) |
| SAV_ID_UNIQUE_IN_SHEET | stg_ref__savings | a savings id is used on one row only | warn | people copy rows in Excel; the last row is the newest edit | flag; keep the last row in the sheet | 1 |
| SAV_AMOUNTS_ADD_UP | stg_ref__savings | savings = baseline − negotiated (tolerance 0.01) | warn | the tracker is the reported number; a mismatch is a question for Finance, not a reason to drop it | flag (`has_amount_mismatch` in `fct_savings`) | 5 |
| ESG_SCORE_RANGE | stg_risk__esg_scores | EcoVadis score between 0 and 100 | warn | the vendor's scale; outside it the score is suspect but the supplier is still real | flag | 0 |
| ESG_FIN_RISK_RANGE | stg_risk__esg_scores | financial risk between 1 and 10 | warn | same as above | flag | 3 |
| (unique) | stg_risk__esg_scores, stg_ref__savings | one row per VAT / per savings id after dedupe | error | a duplicate would double spend at risk or savings | build fails | 0 |
| (stream) | STREAM.RISK_CURRENT | one row per VAT; newest event time wins | by design | late events must not undo newer ones | merge condition `event_time > current.event_time` | tested: late v2 ignored, resend gives 0 changes |

Sources `risk_esg_json` and `ref_savings` have freshness: warn after 8 days, error after 15, because both are weekly.
