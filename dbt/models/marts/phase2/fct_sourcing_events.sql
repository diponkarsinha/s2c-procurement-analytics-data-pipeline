-- One row per sourcing event, with bid statistics, award and savings against the baseline.
with bids as (
    select
        sourcing_event_id,
        count(*)                                as bid_count,
        count(distinct ariba_supplier_id)       as bidder_count,
        max(bid_round)                          as round_count,
        min(bid_amount)                         as lowest_bid_amount
    from {{ ref('stg_ariba__bids') }}
    group by sourcing_event_id
),

contracts as (
    select sourcing_event_id, min(contract_id) as contract_id
    from {{ ref('stg_ariba__contracts') }}
    where sourcing_event_id is not null
    group by sourcing_event_id
)

select
    e.sourcing_event_id::varchar                                        as sourcing_event_id,
    e.event_title::varchar                                              as event_title,
    e.event_type::varchar                                               as event_type,
    e.event_status::varchar                                             as event_status,
    e.request_id::varchar                                               as request_id,
    e.category_id::varchar                                              as category_id,
    x.supplier_key::varchar                                             as awarded_supplier_key,
    c.contract_id::varchar                                              as contract_id,
    e.created_at::timestamp_tz                                          as created_at,
    e.opened_at::timestamp_tz                                           as opened_at,
    e.closed_at::timestamp_tz                                           as closed_at,
    e.awarded_at::timestamp_tz                                          as awarded_at,
    date_trunc('month', e.awarded_at)::date                             as award_month,
    datediff('day', e.opened_at, e.awarded_at)::number(10, 0)           as cycle_days,
    coalesce(b.bid_count, 0)::number(10, 0)                             as bid_count,
    coalesce(b.bidder_count, 0)::number(10, 0)                          as bidder_count,
    coalesce(b.round_count, 0)::number(10, 0)                           as round_count,
    b.lowest_bid_amount::number(18, 2)                                  as lowest_bid_amount,
    e.baseline_amount::number(18, 2)                                    as baseline_amount,
    e.awarded_amount::number(18, 2)                                     as awarded_amount,
    (e.baseline_amount - e.awarded_amount)::number(18, 2)               as savings_amount,
    div0(e.baseline_amount - e.awarded_amount, e.baseline_amount)::number(9, 4) as savings_pct,
    e.baseline_currency::varchar                                        as currency,
    (e.awarded_at is not null)::boolean                                 as is_awarded,
    (coalesce(b.bidder_count, 0) = 1)::boolean                          as is_single_bid
from {{ ref('stg_ariba__sourcing_events') }} as e
left join bids as b on e.sourcing_event_id = b.sourcing_event_id
left join contracts as c on e.sourcing_event_id = c.sourcing_event_id
left join {{ ref('supplier_xref') }} as x
    on x.source_system = 'ARIBA' and e.awarded_ariba_supplier_id = x.source_supplier_id
