-- Date table; mark it as the date table in Power BI (date_day).
-- A view in MART_PHASE1 named DIM_DATE: REPORTER reads marts only, never CORE.
{{ config(materialized='view', alias='dim_date') }}
select *
from {{ ref('dim_date') }}
