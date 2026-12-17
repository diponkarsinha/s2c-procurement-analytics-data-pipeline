-- Category tree flattened to level 1 and 2, plus the Unmapped member.
-- A view in MART_PHASE1 named DIM_CATEGORY: REPORTER reads marts only, never CORE.
{{ config(materialized='view', alias='dim_category') }}
select *
from {{ ref('dim_category') }}
