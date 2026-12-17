-- Quarantined contracts for Power BI page 4 (rule and reason). A view in MART_PHASE1 named CONTRACTS_QUARANTINE.
{{ config(materialized='view', alias='contracts_quarantine') }}
select contract_id, rule_id, reason, source_file, quarantined_at
from {{ ref('contracts_quarantine') }}
