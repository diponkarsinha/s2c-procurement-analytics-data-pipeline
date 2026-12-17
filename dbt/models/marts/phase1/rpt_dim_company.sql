-- Company codes with their region, for Power BI row-level security (USERPRINCIPALNAME → region)
-- and for slicing. A view in MART_PHASE1 named DIM_COMPANY.
{{ config(materialized='view', alias='dim_company') }}
select company_code, company_name, country_code, region
from {{ source('governance', 'company_codes') }}
