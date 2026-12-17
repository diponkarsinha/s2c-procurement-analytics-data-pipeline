-- Check KPI 09 ESG coverage: recompute it from STAGING and RAW by a separate route and compare
-- with MART_PHASE3.KPI_09_ESG_COVERAGE. One row per month x company code; status OK or DIFF.
-- Separate route: as KPI 07 (FX by ASOF JOIN, supplier by VAT, ESG from the RAW JSON).
-- Covered: the order date is inside the assessment's validity (assessed date to next review due).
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

-- Same lines as the spend KPIs: error rules removed (quarantine), deleted lines left out.
kept as (
    select priced.*, s.vat_number
    from priced
    inner join staging.stg_sap__suppliers as s on priced.supplier_id = s.supplier_id
    where priced.quantity > 0
      and priced.net_value_eur is not null
      and not priced.is_deleted
),

-- ESG straight from the RAW JSON: the newest file wins for each VAT.
esg as (
    select
        upper(replace(s.value:supplier.vatNumber::varchar, ' ', ''))   as vat_number,
        s.value:scores.financialRisk::number                           as financial_risk,
        s.value:esg.ecovadisScore::number                              as ecovadis_score,
        try_to_date(s.value:assessedAt::varchar)                       as assessed_date,
        try_to_date(s.value:nextReviewDue::varchar)                    as next_review_due
    from raw.risk_esg_json as r, lateral flatten(input => r.doc:suppliers) as s
    where s.value:supplier.vatNumber is not null
    qualify row_number() over (
        partition by upper(replace(s.value:supplier.vatNumber::varchar, ' ', ''))
        order by r.doc:generatedAt::timestamp_tz desc, try_to_date(s.value:assessedAt::varchar) desc
    ) = 1
),

expected as (
    select
        k.order_month,
        k.company_code,
        sum(k.net_value_eur)                                                           as total_spend_eur,
        sum(iff(k.order_date between e.assessed_date and e.next_review_due, k.net_value_eur, 0)) as covered_spend_eur
    from kept as k
    left join esg as e on k.vat_number = e.vat_number
    group by k.order_month, k.company_code
)

select
    coalesce(e.order_month, m.order_month)              as order_month,
    coalesce(e.company_code, m.company_code)            as company_code,
    e.covered_spend_eur                                 as check_covered_spend_eur,
    m.covered_spend_eur                                 as mart_covered_spend_eur,
    div0(e.covered_spend_eur, e.total_spend_eur)        as check_pct,
    m.esg_coverage_pct                                  as mart_pct,
    iff(
        e.order_month is not null and m.order_month is not null
        and abs(e.total_spend_eur - m.total_spend_eur) <= 0.01
        and abs(e.covered_spend_eur - m.covered_spend_eur) <= 0.01,
        'OK', 'DIFF'
    )                                                   as status
from expected as e
full outer join mart_phase3.kpi_09_esg_coverage as m
    on e.order_month = m.order_month and e.company_code = m.company_code
order by order_month, company_code
