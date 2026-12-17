# Data quality rules, Phase 2

Same three layers and the same severities as Phase 1 (see `docs/dq_rules_phase1.md`): delivery checks in ADF, contract checks, then business rules in dbt. Every dbt test writes its result to `AUDIT.DQ_RESULTS`.

The Phase 2 sources are the Ariba sourcing events (one JSON document with nested bids), the sourcing requests (three API pages of JSON) and the contract approvals (CSV). They land in RAW as VARIANT or text and are typed in staging with `TRY_` casts, so a bad value becomes a null that a rule can count, not a failed load.

| rule_id | table | rule | severity | why this severity | action | rows now (dev) |
|---|---|---|---|---|---|---|
| SEV_STATUS_KNOWN | stg_ariba__sourcing_events | status in Open, Closed, Completed, Cancelled | warn | a new Ariba status should be added to the list, not block the load | flag; the event is kept | 0 |
| SEV_CATEGORY_EXISTS | stg_ariba__sourcing_events | category_id is in the category taxonomy | warn | the event is still real; only the category breakdown is affected | flag; the event shows under an unknown category | 3 |
| SEV_AWARD_AFTER_OPEN | stg_ariba__sourcing_events | awarded_at ≥ opened_at | warn | a negative cycle time would distort KPI 04, but the award itself is valid | flag; investigate in Ariba | 0 |
| BID_AMOUNT_POSITIVE | stg_ariba__bids | bid amount > 0 | warn | a zero bid is usually a placeholder in a round, not a real offer | flag | 0 |
| REQ_CREATED_PARSES | stg_ariba__requests | created time is present and parses as a timestamp | warn | the API sends text; a bad value would drop the request from KPI 08 | flag; the request is kept without a month | 0 |
| REQ_VALUE_PARSES | stg_ariba__requests | estimated value is present and parses as a number | warn | value is for information, not for any KPI | flag | 0 |
| APR_DECISION_KNOWN | stg_ariba__approvals | decision in the known list | warn | an unknown decision is left out of KPI 10, which only counts `Approved` | flag | 0 |
| APR_CONTRACT_EXISTS | stg_ariba__approvals | contract_id exists in the Ariba contracts | warn | an approval can arrive before its contract | flag | 0 |
| (relationship) | fct_approvals → dim_contract | the approved contract is in `dim_contract` | warn | contracts that failed the Phase 1 error rules sit in quarantine, so their approvals point to nothing in the mart | flag; the approvals stay in the fact | 6 (approvals of the quarantined contracts) |
| (relationship) | fct_sourcing_events → dim_category | the event category is in `dim_category` | warn | same 3 events as SEV_CATEGORY_EXISTS, seen again at the mart | flag | 3 |

No Phase 2 rule is an **error**. Sourcing data does not move money, so a wrong row should be visible and counted, not hidden in quarantine. The money rules stay on the PO and invoice side (Phase 1).

Rows in the dev marts after the build: 180 sourcing events, 1,344 bids, 300 requests, 578 approval steps.

The marts have enforced contracts (`contract: enforced: true`): a column whose name or type changes fails the build before any data is written.
