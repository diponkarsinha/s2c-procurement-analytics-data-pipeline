-- Check KPI 06 savings: recompute it from RAW by a separate route and compare with
-- MART_PHASE3.KPI_06_SAVINGS. One row per savings month x category; status OK or DIFF.
-- Separate route: the tracker rows straight from RAW.REF_SAVINGS (last row of a repeated id),
-- the category from the latest version of the event in the RAW Ariba JSON (dbt goes through
-- FCT_SOURCING_EVENTS). Definition: docs/kpi_definitions.md.
with savings as (
    select
        sourcing_event_id,
        date_trunc('month', try_to_date(savings_date))::date     as savings_month,
        try_to_number(baseline_eur, 18, 2)                       as baseline_eur,
        try_to_number(savings_eur, 18, 2)                        as savings_eur,
        coalesce(try_to_boolean(is_validated), false)            as is_validated
    from raw.ref_savings
    qualify row_number() over (
        partition by savings_id order by _loaded_at desc, try_to_number(source_row) desc
    ) = 1
),

events as (
    select e.value:eventId::varchar as sourcing_event_id, e.value:category.id::varchar as category_id
    from raw.ariba_sourcing_events_json as r, lateral flatten(input => r.doc:records) as e
    qualify row_number() over (
        partition by e.value:eventId::varchar
        order by coalesce(e.value:updatedAt::timestamp_tz, e.value:createdDate::timestamp_tz) desc, r._loaded_at desc
    ) = 1
),

expected as (
    select
        s.savings_month,
        ev.category_id,
        count(*)                                     as savings_entries,
        sum(s.savings_eur)                           as reported_savings_eur,
        sum(iff(s.is_validated, s.savings_eur, 0))   as validated_savings_eur
    from savings as s
    left join events as ev on s.sourcing_event_id = ev.sourcing_event_id
    group by 1, 2
)

select
    coalesce(e.savings_month, m.savings_month)          as savings_month,
    coalesce(e.category_id, m.category_id)              as category_id,
    e.reported_savings_eur                              as check_reported_eur,
    m.reported_savings_eur                              as mart_reported_eur,
    e.validated_savings_eur                             as check_validated_eur,
    m.validated_savings_eur                             as mart_validated_eur,
    iff(
        e.savings_entries = m.savings_entries
        and abs(e.reported_savings_eur - m.reported_savings_eur) <= 0.01
        and abs(e.validated_savings_eur - m.validated_savings_eur) <= 0.01,
        'OK', 'DIFF'
    )                                                   as status
from expected as e
full outer join mart_phase3.kpi_06_savings as m
    on equal_null(e.savings_month, m.savings_month) and equal_null(e.category_id, m.category_id)
order by 1, 2
