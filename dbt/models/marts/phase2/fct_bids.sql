-- One row per bid, ranked within its event's final round.
with bids as (
    select
        b.*,
        max(b.bid_round) over (partition by b.sourcing_event_id) as final_round
    from {{ ref('stg_ariba__bids') }} as b
)

select
    bids.bid_key::varchar                                               as bid_key,
    bids.sourcing_event_id::varchar                                     as sourcing_event_id,
    bids.bid_id::varchar                                                as bid_id,
    bids.bid_round::number(10, 0)                                       as bid_round,
    x.supplier_key::varchar                                             as supplier_key,
    bids.ariba_supplier_id::varchar                                     as ariba_supplier_id,
    bids.bid_amount::number(18, 2)                                      as bid_amount,
    bids.currency::varchar                                              as currency,
    bids.submitted_at::timestamp_tz                                     as submitted_at,
    (bids.bid_round = bids.final_round)::boolean                        as is_final_round,
    iff(bids.bid_round = bids.final_round,
        rank() over (partition by bids.sourcing_event_id, bids.bid_round order by bids.bid_amount), null
    )::number(10, 0)                                                    as final_round_rank,
    (bids.ariba_supplier_id = e.awarded_ariba_supplier_id)::boolean     as is_awarded_supplier
from bids
left join {{ ref('stg_ariba__sourcing_events') }} as e on bids.sourcing_event_id = e.sourcing_event_id
left join {{ ref('supplier_xref') }} as x
    on x.source_system = 'ARIBA' and bids.ariba_supplier_id = x.source_supplier_id
