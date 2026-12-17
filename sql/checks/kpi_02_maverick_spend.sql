-- Check KPI 02 maverick spend: recompute it from STAGING by a separate route and compare
-- with MART_PHASE1.KPI_02_MAVERICK_SPEND. One row per month x company code; status OK or DIFF.
-- Separate route: suppliers matched by VAT number directly (dbt goes through the golden key),
-- categories by SAP material group from the category file, FX by ASOF JOIN.
-- Definition: docs/kpi_definitions.md.
with po as (
    select p.*, date_trunc('month', p.order_date)::date as order_month
    from staging.stg_sap__po_items as p
),

priced as (
    select
        po.*,
        iff(po.currency = 'EUR', po.net_value, po.net_value / nullif(fx.rate, 0)) as net_value_eur
    from po
    asof join staging.stg_sap__fx_rates as fx
        match_condition (po.order_month >= fx.rate_month)
        on po.currency = fx.currency
),

kept as (
    select *
    from priced
    where supplier_id in (select supplier_id from staging.stg_sap__suppliers)
      and quantity > 0
      and net_value_eur is not null
      and not is_deleted
),

valid_contracts as (
    select contract_id, vat_number, category_id, start_date, end_date
    from staging.stg_ariba__contracts
    where not is_deleted and contract_status <> 'Draft'
      -- quarantined contracts (ARC_CATEGORY_EXISTS) never reach DIM_CONTRACT
      and category_id in (select category_id from staging.stg_ref__categories)
),

on_contract as (
    select k.po_line_key
    from kept as k
    inner join valid_contracts as c
        on k.contract_id = c.contract_id
       and k.order_date between c.start_date and c.end_date
),

-- Off contract, although a valid contract existed for the same company (VAT) and category.
maverick as (
    select distinct k.po_line_key
    from kept as k
    inner join staging.stg_sap__suppliers as s
        on k.supplier_id = s.supplier_id and s.vat_number is not null
    inner join staging.stg_ref__categories as cat
        on k.material_group = cat.material_group
    inner join valid_contracts as c
        on s.vat_number = c.vat_number
       and cat.category_id = c.category_id
       and k.order_date between c.start_date and c.end_date
    where k.po_line_key not in (select po_line_key from on_contract)
),

expected as (
    select
        k.order_month,
        k.company_code,
        sum(k.net_value_eur)                                       as total_spend_eur,
        sum(iff(mv.po_line_key is not null, k.net_value_eur, 0))   as maverick_spend_eur,
        count(mv.po_line_key)                                      as maverick_lines
    from kept as k
    left join maverick as mv on k.po_line_key = mv.po_line_key
    group by k.order_month, k.company_code
)

select
    coalesce(e.order_month, m.order_month)              as order_month,
    coalesce(e.company_code, m.company_code)            as company_code,
    e.maverick_spend_eur                                as check_maverick_spend_eur,
    m.maverick_spend_eur                                as mart_maverick_spend_eur,
    e.maverick_lines                                    as check_maverick_lines,
    m.maverick_lines                                    as mart_maverick_lines,
    div0(e.maverick_spend_eur, e.total_spend_eur)       as check_pct,
    m.maverick_spend_pct                                as mart_pct,
    iff(
        e.order_month is not null and m.order_month is not null
        and abs(e.total_spend_eur - m.total_spend_eur) <= 0.01
        and abs(e.maverick_spend_eur - m.maverick_spend_eur) <= 0.01
        and e.maverick_lines = m.maverick_lines,
        'OK', 'DIFF'
    )                                                   as status
from expected as e
full outer join mart_phase1.kpi_02_maverick_spend as m
    on e.order_month = m.order_month and e.company_code = m.company_code
order by order_month, company_code
