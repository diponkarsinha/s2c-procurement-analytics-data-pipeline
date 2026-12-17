-- Contracts with term, status and value.
-- A view in MART_PHASE1 named DIM_CONTRACT: REPORTER reads marts only, never CORE.
{{ config(materialized='view', alias='dim_contract') }}
select *
from {{ ref('dim_contract') }}
