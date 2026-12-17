-- KPI 04: sourcing cycle time, days from event open to award (awarded events only).
select
    award_month,
    category_id,
    count(*)::number(10, 0)                         as awarded_events,
    avg(cycle_days)::number(10, 1)                  as avg_cycle_days,
    median(cycle_days)::number(10, 1)               as median_cycle_days
from {{ ref('fct_sourcing_events') }}
where is_awarded
group by award_month, category_id
