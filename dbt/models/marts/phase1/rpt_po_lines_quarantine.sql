-- Quarantined PO lines for Power BI page 4 (rule and reason only, no amounts).
-- A view in MART_PHASE1 named PO_LINES_QUARANTINE.
{{ config(materialized='view', alias='po_lines_quarantine') }}
select po_line_key, rule_id, reason, source_file, quarantined_at
from {{ ref('po_lines_quarantine') }}
