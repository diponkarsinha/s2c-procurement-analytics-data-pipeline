-- Check KPI 05 competition: count distinct bidders straight from the RAW bids arrays and compare
-- with MART_PHASE2.KPI_05_COMPETITION. One row per award month x category; status OK or DIFF.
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

per_event as (
    select
        l.ev:eventId::varchar                                       as event_id,
        date_trunc('month', l.ev:awardDate::timestamp_tz)::date     as award_month,
        l.ev:category.id::varchar                                   as category_id,
        count(distinct b.value:supplier.aribaId::varchar)           as bidders
    from latest as l, lateral flatten(input => l.ev:bids, outer => true) as b
    where l.ev:awardDate is not null and l.ev:awardDate::varchar <> ''
    group by 1, 2, 3
),

expected as (
    select award_month, category_id, count(*) as events, avg(bidders) as avg_bidders,
           div0(count_if(bidders = 1), count(*)) as single_pct
    from per_event
    group by 1, 2
)

select
    coalesce(e.award_month, m.award_month)       as award_month,
    coalesce(e.category_id, m.category_id)       as category_id,
    e.avg_bidders                                as check_avg_bidders,
    m.avg_bidders_per_event                      as mart_avg_bidders,
    e.single_pct                                 as check_single_pct,
    m.single_bid_event_pct                       as mart_single_pct,
    iff(e.events = m.awarded_events
        and abs(e.avg_bidders - m.avg_bidders_per_event) <= 0.005
        and abs(e.single_pct - m.single_bid_event_pct) <= 0.0001, 'OK', 'DIFF') as status
from expected as e
full outer join mart_phase2.kpi_05_competition as m
    on e.award_month = m.award_month and e.category_id = m.category_id
order by 1, 2
