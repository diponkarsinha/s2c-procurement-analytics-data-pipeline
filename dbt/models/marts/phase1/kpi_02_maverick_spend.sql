-- KPI 02: off-contract spend where a valid contract existed for the same supplier and category.
select
    order_month,
    company_code,
    sum(net_value_eur)                                          as total_spend_eur,
    sum(iff(is_maverick, net_value_eur, 0))                     as maverick_spend_eur,
    count_if(is_maverick)                                       as maverick_lines,
    div0(sum(iff(is_maverick, net_value_eur, 0)), sum(net_value_eur)) as maverick_spend_pct
from {{ ref('fct_spend') }}
where not is_deleted
group by order_month, company_code
