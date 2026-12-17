select
    cost_center_id,
    controlling_area,
    company_code,
    cost_center_name,
    business_unit,
    responsible_person,
    valid_from,
    valid_to
from {{ ref('stg_sap__cost_centers') }}

union all

select 'UNKNOWN', null, null, 'Unknown', 'Unknown', null, null, null
