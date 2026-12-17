-- Every SAP supplier number and Ariba supplier id mapped to one golden supplier (by VAT number).
-- SAP holds the same company under several LIFNR (rule SUP_VAT_SHARED): they share one golden key.
with sap as (
    select supplier_id as source_supplier_id, 'SAP' as source_system, vat_number
    from {{ ref('stg_sap__suppliers') }}
    where vat_number is not null
),

ariba as (
    -- Ariba ids come from contracts and, since Phase 2, from bids (bidders without a contract yet)
    select distinct source_supplier_id, 'ARIBA' as source_system, vat_number
    from (
        select ariba_supplier_id as source_supplier_id, vat_number from {{ ref('stg_ariba__contracts') }}
        union all
        select ariba_supplier_id, vat_number from {{ ref('stg_ariba__bids') }}
    )
    where vat_number is not null
)

select
    {{ dbt_utils.generate_surrogate_key(['vat_number']) }} as supplier_key,
    source_system,
    source_supplier_id,
    vat_number
from (
    select * from sap
    union all
    select * from ariba
)
