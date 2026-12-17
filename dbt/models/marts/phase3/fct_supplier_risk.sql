-- One row per golden supplier: current risk and ESG, and the spend of the last 12 months.
with spend as (
    select supplier_key, sum(net_value_eur) as spend_12m_eur
    from {{ ref('fct_spend') }}
    where not is_deleted and order_date >= dateadd('month', -12, current_date)
    group by supplier_key
)

select
    r.supplier_key::varchar                                             as supplier_key,
    d.supplier_name::varchar                                            as supplier_name,
    d.country_code::varchar                                             as country_code,
    r.financial_risk::number(10, 0)                                     as financial_risk,
    r.ecovadis_score::number(10, 0)                                     as ecovadis_score,
    r.esg_medal::varchar                                                as esg_medal,
    r.esg_assessed_date::date                                           as esg_assessed_date,
    r.esg_next_review_due::date                                         as esg_next_review_due,
    r.event_risk_level::varchar                                         as event_risk_level,
    r.last_event_at::timestamp_tz                                       as last_event_at,
    r.has_esg_assessment::boolean                                       as has_esg_assessment,
    r.is_high_risk::boolean                                             as is_high_risk,
    coalesce(s.spend_12m_eur, 0)::number(18, 2)                         as spend_12m_eur
from {{ ref('supplier_risk') }} as r
inner join {{ ref('dim_supplier') }} as d on r.supplier_key = d.supplier_key
left join spend as s on r.supplier_key = s.supplier_key
