-- One row per bid (FLATTEN of the bids array of the latest version of each event).
with events as (
    select sourcing_event_id, bids, loaded_at from {{ ref('stg_ariba__sourcing_events') }}
)

select
    events.sourcing_event_id || '-' || b.value:bidId::varchar        as bid_key,
    events.sourcing_event_id,
    b.value:bidId::varchar                                           as bid_id,
    b.value:round::number                                            as bid_round,
    b.value:supplier.aribaId::varchar                                as ariba_supplier_id,
    b.value:supplier.name::varchar                                   as supplier_name,
    upper(replace(b.value:supplier.vatNumber::varchar, ' ', ''))     as vat_number,
    b.value:bidAmount::number(18, 2)                                 as bid_amount,
    b.value:currency::varchar                                        as currency,
    b.value:submittedAt::timestamp_tz                                as submitted_at,
    events.loaded_at
from events,
    lateral flatten(input => events.bids) as b
qualify row_number() over (partition by bid_key order by submitted_at desc) = 1
