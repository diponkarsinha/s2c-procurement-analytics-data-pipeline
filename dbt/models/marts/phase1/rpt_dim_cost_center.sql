-- Cost centers, plus the Unknown member.
-- A view in MART_PHASE1 named DIM_COST_CENTER: REPORTER reads marts only, never CORE.
{{ config(materialized='view', alias='dim_cost_center') }}
select *
from {{ ref('dim_cost_center') }}
