-- One rate per currency and month, no gaps: a month without a rate uses the latest earlier
-- month (rule POI_FX_AVAILABLE, flagged with is_carried_forward). EUR is 1.
with months as (
    select distinct month_start as rate_month from {{ ref('dim_date') }}
),

currencies as (
    select distinct currency from {{ ref('stg_sap__fx_rates') }}
),

grid as (
    select m.rate_month, c.currency
    from months as m cross join currencies as c
),

filled as (
    select
        g.rate_month,
        g.currency,
        r.rate as published_rate,
        last_value(r.rate ignore nulls) over (
            partition by g.currency order by g.rate_month
            rows between unbounded preceding and current row
        ) as rate
    from grid as g
    left join {{ ref('stg_sap__fx_rates') }} as r
        on g.rate_month = r.rate_month and g.currency = r.currency
)

select rate_month, currency, rate, published_rate is null as is_carried_forward
from filled
where rate is not null

union all

select month_start, 'EUR', 1, false
from (select distinct month_start from {{ ref('dim_date') }})
