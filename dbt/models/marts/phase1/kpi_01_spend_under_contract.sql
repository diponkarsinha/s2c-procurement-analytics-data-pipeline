-- KPI 01: share of spend (EUR) on PO lines covered by a valid contract at order date.
select
    order_month,
    company_code,
    sum(net_value_eur)                                                  as total_spend_eur,
    sum(iff(is_on_valid_contract, net_value_eur, 0))                    as contract_spend_eur,
    div0(sum(iff(is_on_valid_contract, net_value_eur, 0)), sum(net_value_eur)) as spend_under_contract_pct
from {{ ref('fct_spend') }}
where not is_deleted
group by order_month, company_code
