-- KPI 09: share of spend with suppliers that have an ESG assessment valid on the order date,
-- and the spend-weighted EcoVadis score of the assessed spend.
with spend as (
    select
        f.order_month,
        f.company_code,
        f.net_value_eur,
        r.ecovadis_score,
        coalesce(f.order_date between r.esg_assessed_date and r.esg_next_review_due, false) as is_covered
    from {{ ref('fct_spend') }} as f
    left join {{ ref('supplier_risk') }} as r on f.supplier_key = r.supplier_key
    where not f.is_deleted
)

select
    order_month,
    company_code,
    sum(net_value_eur)::number(18, 2)                                           as total_spend_eur,
    sum(iff(is_covered, net_value_eur, 0))::number(18, 2)                       as covered_spend_eur,
    div0(sum(iff(is_covered, net_value_eur, 0)), sum(net_value_eur))::number(9, 4) as esg_coverage_pct,
    div0(sum(iff(is_covered, net_value_eur * ecovadis_score, 0)),
         sum(iff(is_covered, net_value_eur, 0)))::number(9, 2)                  as weighted_ecovadis_score
from spend
group by order_month, company_code
