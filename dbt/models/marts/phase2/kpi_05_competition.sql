-- KPI 05: competition, distinct bidding suppliers per awarded event, and the share of single-bid events.
select
    award_month,
    category_id,
    count(*)::number(10, 0)                         as awarded_events,
    avg(bidder_count)::number(10, 2)                as avg_bidders_per_event,
    div0(count_if(is_single_bid), count(*))::number(9, 4) as single_bid_event_pct
from {{ ref('fct_sourcing_events') }}
where is_awarded
group by award_month, category_id
