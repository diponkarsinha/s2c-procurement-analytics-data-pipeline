-- KPI 03: paid vs agreed price on contract lines, in EUR. Positive = paid more than the contract price.
select
    order_month,
    company_code,
    count_if(price_variance_eur is not null)                                    as lines_compared,
    sum(iff(price_variance_eur is not null, net_value_eur, 0))                  as compared_spend_eur,
    sum(price_variance_eur)                                                     as price_variance_eur,
    div0(sum(price_variance_eur), sum(iff(price_variance_eur is not null, net_value_eur, 0))) as price_variance_pct
from {{ ref('fct_spend') }}
where not is_deleted
group by order_month, company_code
