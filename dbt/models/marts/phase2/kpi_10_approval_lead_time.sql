-- KPI 10: approval lead time, days from the first approval step to the final one, per contract;
-- reported by the month of the final approval.
with per_contract as (
    select
        contract_id,
        min(decided_at)                                         as first_decided_at,
        max(decided_at)                                         as final_decided_at,
        count(*)                                                as steps
    from {{ ref('fct_approvals') }}
    where decision = 'Approved'
    group by contract_id
)

select
    date_trunc('month', final_decided_at)::date                     as approval_month,
    count(*)::number(10, 0)                                         as approved_contracts,
    avg(steps)::number(10, 2)                                       as avg_steps,
    avg(datediff('hour', first_decided_at, final_decided_at) / 24)::number(10, 1)    as avg_lead_days,
    median(datediff('hour', first_decided_at, final_decided_at) / 24)::number(10, 1) as median_lead_days
from per_contract
group by approval_month
