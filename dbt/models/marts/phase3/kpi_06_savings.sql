-- KPI 06: savings reported in the tracker and the part validated by Finance, per month and category.
select
    savings_month,
    category_id,
    count(*)::number(10, 0)                                                     as savings_entries,
    sum(baseline_eur)::number(18, 2)                                            as baseline_eur,
    sum(savings_eur)::number(18, 2)                                             as reported_savings_eur,
    sum(iff(is_validated, savings_eur, 0))::number(18, 2)                       as validated_savings_eur,
    div0(sum(iff(is_validated, savings_eur, 0)), sum(baseline_eur))::number(9, 4) as validated_savings_pct
from {{ ref('fct_savings') }}
group by savings_month, category_id
