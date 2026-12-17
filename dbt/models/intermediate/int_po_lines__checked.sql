-- Every PO line with its lookups, EUR amounts, contract status and data-quality result.
--   dq_flags      : warn rules broken (row kept, flagged)
--   dq_error_rule : first error rule broken (row goes to quarantine, not to the marts)
-- Rule ids and severities: docs/dq_rules_phase1.md.
with po as (
    select * from {{ ref('stg_sap__po_items') }}
),

suppliers as (
    select supplier_id, is_blocked from {{ ref('stg_sap__suppliers') }}
),

xref as (
    select source_supplier_id, supplier_key from {{ ref('supplier_xref') }} where source_system = 'SAP'
),

categories as (
    select material_group, category_id from {{ ref('dim_category') }} where material_group is not null
),

contracts as (
    select * from {{ ref('dim_contract') }}
),

fx as (
    select * from {{ ref('fx_monthly') }}
),

joined as (
    select
        po.*,
        date_trunc('month', po.order_date)::date                 as order_month,
        xref.supplier_key,
        suppliers.supplier_id is not null                         as supplier_exists,
        coalesce(suppliers.is_blocked, false)                     as is_supplier_blocked,
        coalesce(categories.category_id, 'UNMAPPED')              as category_id,
        cc.cost_center_id is not null                             as cost_center_exists,
        fx.rate                                                   as fx_rate,
        coalesce(fx.is_carried_forward, true)                     as is_fx_carried_forward,
        c.contract_id is not null
            and po.order_date between c.start_date and c.end_date
            and not c.is_deleted
            and c.contract_status <> 'Draft'                      as is_on_valid_contract,
        cp.contract_unit_price,
        cfx.rate                                                  as contract_fx_rate
    from po
    left join suppliers on po.supplier_id = suppliers.supplier_id
    left join xref on po.supplier_id = xref.source_supplier_id
    left join categories on po.material_group = categories.material_group
    left join {{ ref('stg_sap__cost_centers') }} as cc on po.cost_center_id = cc.cost_center_id
    left join fx on po.currency = fx.currency and fx.rate_month = date_trunc('month', po.order_date)::date
    left join contracts as c on po.contract_id = c.contract_id
    left join {{ ref('contract_prices') }} as cp
        on po.contract_id = cp.contract_id and po.material_group = cp.material_group
    left join fx as cfx on cp.currency = cfx.currency and cfx.rate_month = date_trunc('month', po.order_date)::date
),

-- Off-contract buying: no valid contract on the line, but one exists for the same supplier and category.
maverick as (
    select distinct j.po_line_key
    from joined as j
    inner join contracts as c
        on j.supplier_key = c.supplier_key
       and j.category_id = c.category_id
       and j.order_date between c.start_date and c.end_date
       and not c.is_deleted
       and c.contract_status <> 'Draft'
    where not j.is_on_valid_contract
),

measured as (
    select
        joined.*,
        {{ to_eur('net_value', 'currency', 'fx_rate') }}                              as net_value_eur,
        net_price / nullif(price_unit, 0)                                             as unit_price,
        {{ to_eur('net_price / nullif(price_unit, 0)', 'currency', 'fx_rate') }}      as unit_price_eur,
        {{ to_eur('contract_unit_price', "'X'", 'contract_fx_rate') }}                as contract_unit_price_eur,
        maverick.po_line_key is not null                                              as is_maverick
    from joined
    left join maverick on joined.po_line_key = maverick.po_line_key
)

select
    measured.*,
    iff(is_on_valid_contract and contract_unit_price_eur is not null,
        (unit_price_eur - contract_unit_price_eur) * quantity, null)                 as price_variance_eur,
    array_construct_compact(
        iff(abs(net_value - quantity * net_price / nullif(price_unit, 0)) > {{ var('netwr_tolerance') }},
            'POI_NETWR_CALC', null),
        iff(is_deleted, 'POI_DELETED', null),
        iff(category_id = 'UNMAPPED', 'POI_CATEGORY_MAPPED', null),
        iff(cost_center_id is not null and not cost_center_exists, 'POI_COST_CENTER_EXISTS', null),
        iff(currency <> '{{ var("reporting_currency") }}' and is_fx_carried_forward, 'POI_FX_AVAILABLE', null),
        iff(is_supplier_blocked, 'SUP_BLOCKED', null)
    )                                                                                 as dq_flags,
    case
        when not supplier_exists then 'POI_SUPPLIER_EXISTS'
        when quantity is null or quantity <= 0 then 'POI_QTY_POSITIVE'
        when net_value_eur is null then 'POI_FX_AVAILABLE'
    end                                                                               as dq_error_rule
from measured
