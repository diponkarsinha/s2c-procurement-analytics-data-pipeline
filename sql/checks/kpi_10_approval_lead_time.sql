-- Check KPI 10 approval lead time: recompute from the RAW approvals CSV rows and compare with
-- MART_PHASE2.KPI_10_APPROVAL_LEAD_TIME. One row per month of final approval; status OK or DIFF.
with steps as (
    select contract_id, try_to_timestamp_tz(decided_at) as decided_at
    from raw.ariba_contract_approvals
    where decision = 'Approved'
    qualify row_number() over (partition by approval_id order by _loaded_at desc) = 1
),

per_contract as (
    select contract_id, min(decided_at) as first_at, max(decided_at) as final_at
    from steps
    group by 1
),

expected as (
    select date_trunc('month', final_at)::date as approval_month, count(*) as contracts,
           avg(datediff('hour', first_at, final_at) / 24) as avg_days
    from per_contract
    group by 1
)

select
    coalesce(e.approval_month, m.approval_month)     as approval_month,
    e.contracts                                      as check_contracts,
    m.approved_contracts                             as mart_contracts,
    e.avg_days                                       as check_avg_days,
    m.avg_lead_days                                  as mart_avg_days,
    iff(e.contracts = m.approved_contracts and abs(e.avg_days - m.avg_lead_days) <= 0.05, 'OK', 'DIFF') as status
from expected as e
full outer join mart_phase2.kpi_10_approval_lead_time as m
    on e.approval_month = m.approval_month
order by 1
