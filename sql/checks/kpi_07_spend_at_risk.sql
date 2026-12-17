-- Check KPI 07 spend at risk: recompute it from STAGING and RAW by a separate route and compare
-- with MART_PHASE3.KPI_07_SPEND_AT_RISK. One row per month x company code; status OK or DIFF.
-- Separate route: FX by ASOF JOIN on the published rates, supplier by VAT from the SAP supplier
-- rows (dbt goes through the golden supplier key), ESG scores straight from the RAW JSON, risk
-- events from STREAM.RISK_CURRENT (the table the Snowpark task merges into).
-- High risk: financial risk >= 7, EcoVadis score < 45, or a HIGH risk event (dbt vars
-- high_financial_risk and low_ecovadis_score). Definition: docs/kpi_definitions.md.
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

high_risk as (
    select vat_number from esg where financial_risk >= 7 or ecovadis_score < 45
    union
    select upper(replace(vat_number, ' ', '')) from stream.risk_current where risk_level = 'HIGH'
),

expected as (
    select
        k.order_month,
        k.company_code,
        sum(k.net_value_eur)                                        as total_spend_eur,
        sum(iff(h.vat_number is not null, k.net_value_eur, 0))      as high_risk_spend_eur
    from kept as k
    left join high_risk as h on k.vat_number = h.vat_number
    group by k.order_month, k.company_code
)

select
    coalesce(e.order_month, m.order_month)              as order_month,
    coalesce(e.company_code, m.company_code)            as company_code,
    e.high_risk_spend_eur                               as check_high_risk_spend_eur,
    m.high_risk_spend_eur                               as mart_high_risk_spend_eur,
    div0(e.high_risk_spend_eur, e.total_spend_eur)      as check_pct,
    m.spend_at_risk_pct                                 as mart_pct,
    iff(
        e.order_month is not null and m.order_month is not null
        and abs(e.total_spend_eur - m.total_spend_eur) <= 0.01
        and abs(e.high_risk_spend_eur - m.high_risk_spend_eur) <= 0.01,
        'OK', 'DIFF'
    )                                                   as status
from expected as e
full outer join mart_phase3.kpi_07_spend_at_risk as m
    on e.order_month = m.order_month and e.company_code = m.company_code
order by order_month, company_code
