-- Check KPI 03 price variance: recompute it from STAGING by a separate route and compare
-- with MART_PHASE1.KPI_03_PRICE_VARIANCE. One row per month x company code; status OK or DIFF.
-- Separate route: contract prices read from the contract line items here, both prices turned
-- into EUR by ASOF JOIN on the published rates. Positive variance = paid more than agreed.
-- Definition: docs/kpi_definitions.md.
with po as (
    select p.*, date_trunc('month', p.order_date)::date as order_month
    from staging.stg_sap__po_items as p
),

priced as (
    select
        po.*,
        fx.rate                                                                    as po_rate,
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

-- First contract line per contract and material group carries the agreed unit price.
contract_price as (
    select
        c.contract_id,
        li.value:materialGroup::varchar        as material_group,
        li.value:unitPrice::number(18, 4)      as contract_unit_price,
        c.currency                             as contract_currency
    from staging.stg_ariba__contracts as c,
        lateral flatten(input => c.line_items) as li
    qualify row_number() over (
        partition by c.contract_id, li.value:materialGroup::varchar
        order by li.value:lineNo::number
    ) = 1
),

pairs as (
    select
        k.order_month,
        k.company_code,
        k.net_value_eur,
        k.quantity,
        iff(k.currency = 'EUR', k.net_price / nullif(k.price_unit, 0),
            k.net_price / nullif(k.price_unit, 0) / nullif(k.po_rate, 0))        as paid_unit_price_eur,
        cp.contract_unit_price,
        cp.contract_currency
    from kept as k
    inner join staging.stg_ariba__contracts as c
        on k.contract_id = c.contract_id
       and k.order_date between c.start_date and c.end_date
       and not c.is_deleted
       and c.contract_status <> 'Draft'
       -- quarantined contracts (ARC_CATEGORY_EXISTS) never reach DIM_CONTRACT
       and c.category_id in (select category_id from staging.stg_ref__categories)
    inner join contract_price as cp
        on k.contract_id = cp.contract_id and k.material_group = cp.material_group
),

compared as (
    select
        p.order_month,
        p.company_code,
        p.net_value_eur,
        (p.paid_unit_price_eur
         - iff(p.contract_currency = 'EUR', p.contract_unit_price,
               p.contract_unit_price / nullif(cfx.rate, 0))) * p.quantity       as variance_eur
    from pairs as p
    asof join staging.stg_sap__fx_rates as cfx
        match_condition (p.order_month >= cfx.rate_month)
        on p.contract_currency = cfx.currency
),

expected as (
    select
        order_month,
        company_code,
        count_if(variance_eur is not null)                         as lines_compared,
        sum(iff(variance_eur is not null, net_value_eur, 0))       as compared_spend_eur,
        sum(variance_eur)                                          as price_variance_eur
    from compared
    group by order_month, company_code
)

-- The mart has a row for every month x company with spend; months with no compared line
-- have lines_compared = 0 there and no row here. Those count as OK.
select
    coalesce(e.order_month, m.order_month)              as order_month,
    coalesce(e.company_code, m.company_code)            as company_code,
    e.lines_compared                                    as check_lines_compared,
    m.lines_compared                                    as mart_lines_compared,
    e.price_variance_eur                                as check_price_variance_eur,
    m.price_variance_eur                                as mart_price_variance_eur,
    div0(e.price_variance_eur, e.compared_spend_eur)    as check_pct,
    m.price_variance_pct                                as mart_pct,
    iff(
        coalesce(e.lines_compared, 0) = coalesce(m.lines_compared, 0)
        and abs(coalesce(e.price_variance_eur, 0) - coalesce(m.price_variance_eur, 0)) <= 0.01
        and abs(coalesce(e.compared_spend_eur, 0) - coalesce(m.compared_spend_eur, 0)) <= 0.01,
        'OK', 'DIFF'
    )                                                   as status
from expected as e
full outer join mart_phase1.kpi_03_price_variance as m
    on e.order_month = m.order_month and e.company_code = m.company_code
order by order_month, company_code
