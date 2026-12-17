-- Every Ariba contract with the first error rule it breaks (docs/dq_rules_phase1.md).
-- dq_error_rule not null -> QUARANTINE.CONTRACTS_QUARANTINE, never DIM_CONTRACT.
select
    c.*,
    case
        when c.end_date < c.start_date then 'ARC_DATES_ORDER'
        when cat.category_id is null then 'ARC_CATEGORY_EXISTS'
    end as dq_error_rule
from {{ ref('stg_ariba__contracts') }} as c
left join {{ ref('stg_ref__categories') }} as cat on c.category_id = cat.category_id
