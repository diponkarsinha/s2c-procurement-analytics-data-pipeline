-- Data quality results for Power BI page 4. A view in MART_PHASE1 named DQ_RESULTS.
{{ config(materialized='view', alias='dq_results') }}
select run_id, test_name, rule_id, severity, status, failed_rows, reason, target, checked_at
from {{ source('audit', 'dq_results') }}
