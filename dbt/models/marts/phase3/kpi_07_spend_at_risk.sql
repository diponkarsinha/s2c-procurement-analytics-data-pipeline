-- KPI 07: share of spend with suppliers that are high risk today (financial risk, ESG score or a
-- HIGH risk event). Uses the current risk status for every month: "how exposed is our spend now".
select
    f.order_month,
    f.company_code,
    sum(f.net_value_eur)::number(18, 2)                                                 as total_spend_eur,
    sum(iff(r.is_high_risk, f.net_value_eur, 0))::number(18, 2)                         as high_risk_spend_eur,
    div0(sum(iff(r.is_high_risk, f.net_value_eur, 0)), sum(f.net_value_eur))::number(9, 4) as spend_at_risk_pct
from {{ ref('fct_spend') }} as f
left join {{ ref('supplier_risk') }} as r on f.supplier_key = r.supplier_key
where not f.is_deleted
group by f.order_month, f.company_code
