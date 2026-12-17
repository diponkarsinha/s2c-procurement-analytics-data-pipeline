-- Check KPI 04 sourcing cycle time: recompute from RAW JSON (not STAGING) and compare with
-- MART_PHASE2.KPI_04_SOURCING_CYCLE_TIME. One row per award month x category; status OK or DIFF.
-- Separate route: latest version of each event picked by file date here, cycle days from the raw dates.
with events as (
    select e.value as ev, r._loaded_at
    from raw.ariba_sourcing_events_json as r, lateral flatten(input => r.doc:records) as e
),

latest as (
    select ev
    from events
    qualify row_number() over (
        partition by ev:eventId::varchar
        order by coalesce(ev:updatedAt::timestamp_tz, ev:createdDate::timestamp_tz) desc, _loaded_at desc
    ) = 1
),

expected as (
    select
        date_trunc('month', ev:awardDate::timestamp_tz)::date                    as award_month,
        ev:category.id::varchar                                                  as category_id,
        count(*)                                                                 as awarded_events,
        avg(datediff('day', ev:openDate::timestamp_tz, ev:awardDate::timestamp_tz)) as avg_cycle_days
    from latest
    where ev:awardDate is not null and ev:awardDate::varchar <> ''
    group by 1, 2
)

select
    coalesce(e.award_month, m.award_month)       as award_month,
    coalesce(e.category_id, m.category_id)       as category_id,
    e.awarded_events                             as check_events,
    m.awarded_events                             as mart_events,
    e.avg_cycle_days                             as check_avg_days,
    m.avg_cycle_days                             as mart_avg_days,
    iff(e.awarded_events = m.awarded_events and abs(e.avg_cycle_days - m.avg_cycle_days) <= 0.05, 'OK', 'DIFF') as status
from expected as e
full outer join mart_phase2.kpi_04_sourcing_cycle_time as m
    on e.award_month = m.award_month and e.category_id = m.category_id
order by 1, 2
