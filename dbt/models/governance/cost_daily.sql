-- Cost per day and warehouse from ACCOUNT_USAGE (lags up to ~3 h). Credits come from the metering
-- history (what is billed), query counts and the slowest query from the query history.
-- Price per credit is a var: it depends on the edition and region of the account.
{{ config(
    enabled=var('enable_cost_views', false),
    schema='governance',
    materialized='view'
) }}

with credits as (
    select
        start_time::date                    as usage_date,
        warehouse_name,
        sum(credits_used)                   as credits_used,
        sum(credits_used_compute)           as credits_compute,
        sum(credits_used_cloud_services)    as credits_cloud_services
    from {{ source('account_usage', 'warehouse_metering_history') }}
    where start_time >= dateadd('day', -90, current_date())
    group by 1, 2
),

queries as (
    select
        start_time::date                                    as usage_date,
        warehouse_name,
        count(*)                                            as queries,
        count_if(execution_status <> 'SUCCESS')             as failed_queries,
        max(total_elapsed_time) / 1000                      as slowest_query_seconds,
        max_by(query_id, total_elapsed_time)                as slowest_query_id
    from {{ source('account_usage', 'query_history') }}
    where start_time >= dateadd('day', -90, current_date())
      and warehouse_name is not null
    group by 1, 2
)

select
    c.usage_date,
    c.warehouse_name,
    c.credits_used,
    c.credits_compute,
    c.credits_cloud_services,
    round(c.credits_used * {{ var('price_per_credit_usd', 3.0) }}, 2)   as estimated_cost_usd,
    q.queries,
    q.failed_queries,
    q.slowest_query_seconds,
    q.slowest_query_id
from credits as c
left join queries as q
    on c.usage_date = q.usage_date and c.warehouse_name = q.warehouse_name
