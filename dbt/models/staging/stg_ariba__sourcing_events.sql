-- One row per sourcing event. Each RAW row is a whole file {"records": [...]}; FLATTEN makes rows.
-- A later delivery of the same event wins by updatedAt (events change status: Open → Closed → Completed).
with source as (
    select * from {{ source('raw', 'ariba_sourcing_events_json') }}
),

events as (
    select
        e.value             as event_doc,
        source._file_name   as source_file,
        source._loaded_at   as loaded_at
    from source,
        lateral flatten(input => source.doc:records) as e
)

select
    event_doc:eventId::varchar                          as sourcing_event_id,
    event_doc:title::varchar                            as event_title,
    event_doc:eventType::varchar                        as event_type,
    event_doc:status::varchar                           as event_status,
    event_doc:request.requestId::varchar                as request_id,
    event_doc:category.id::varchar                      as category_id,
    event_doc:createdDate::timestamp_tz                 as created_at,
    event_doc:openDate::timestamp_tz                    as opened_at,
    event_doc:closeDate::timestamp_tz                   as closed_at,
    event_doc:awardDate::timestamp_tz                   as awarded_at,
    event_doc:baselineSpend.amount::number(18, 2)       as baseline_amount,
    event_doc:baselineSpend.currency::varchar           as baseline_currency,
    event_doc:award.aribaSupplierId::varchar            as awarded_ariba_supplier_id,
    event_doc:award.awardedAmount::number(18, 2)        as awarded_amount,
    coalesce(event_doc:updatedAt::timestamp_tz, event_doc:createdDate::timestamp_tz) as updated_at,
    event_doc:bids                                      as bids,
    source_file,
    loaded_at
from events
qualify row_number() over (
    partition by event_doc:eventId::varchar
    order by coalesce(event_doc:updatedAt::timestamp_tz, event_doc:createdDate::timestamp_tz) desc, loaded_at desc
) = 1
