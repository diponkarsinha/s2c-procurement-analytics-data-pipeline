-- Check KPI 01 spend under contract: recompute it from STAGING by a separate route and compare
-- with MART_PHASE1.KPI_01_SPEND_UNDER_CONTRACT. One row per month x company code; status OK or DIFF.
-- Separate route: FX by ASOF JOIN on the published rates (dbt uses the filled FX_MONTHLY grid),
-- contract validity straight from the Ariba staging rows (dbt goes through DIM_CONTRACT).
-- Run in Snowsight as TRANSFORMER_<ENV> with the environment's database selected, or with
-- `python scripts/kpi_checks.py --env dev`. Definition: docs/kpi_definitions.md.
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

-- Same lines as the KPI: error rules removed (they sit in quarantine), deleted lines left out.
kept as (
    select *
    from priced
    where supplier_id in (select supplier_id from staging.stg_sap__suppliers)
      and quantity > 0
      and net_value_eur is not null
      and not is_deleted
),

valid as (
    select k.po_line_key
    from kept as k
    inner join staging.stg_ariba__contracts as c
        on k.contract_id = c.contract_id
       and k.order_date between c.start_date and c.end_date
       and not c.is_deleted
       and c.contract_status <> 'Draft'
       -- quarantined contracts (ARC_CATEGORY_EXISTS) never reach DIM_CONTRACT
       and c.category_id in (select category_id from staging.stg_ref__categories)
),

expected as (
    select
        k.order_month,
        k.company_code,
        sum(k.net_value_eur)                                       as total_spend_eur,
        sum(iff(v.po_line_key is not null, k.net_value_eur, 0))    as contract_spend_eur
    from kept as k
    left join valid as v on k.po_line_key = v.po_line_key
    group by k.order_month, k.company_code
)

select
    coalesce(e.order_month, m.order_month)              as order_month,
    coalesce(e.company_code, m.company_code)            as company_code,
    e.total_spend_eur                                   as check_total_spend_eur,
    m.total_spend_eur                                   as mart_total_spend_eur,
    e.contract_spend_eur                                as check_contract_spend_eur,
    m.contract_spend_eur                                as mart_contract_spend_eur,
    div0(e.contract_spend_eur, e.total_spend_eur)       as check_pct,
    m.spend_under_contract_pct                          as mart_pct,
    iff(
        e.order_month is not null and m.order_month is not null
        and abs(e.total_spend_eur - m.total_spend_eur) <= 0.01
        and abs(e.contract_spend_eur - m.contract_spend_eur) <= 0.01,
        'OK', 'DIFF'
    )                                                   as status
from expected as e
full outer join mart_phase1.kpi_01_spend_under_contract as m
    on e.order_month = m.order_month and e.company_code = m.company_code
order by order_month, company_code
