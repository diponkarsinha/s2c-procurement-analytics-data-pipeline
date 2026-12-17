-- Marked date table for Power BI (one row per day).
with days as (
    {{ dbt_utils.date_spine(datepart="day", start_date="'2024-01-01'::date", end_date="'2029-01-01'::date") }}
)

select
    date_day::date                                  as date_day,
    year(date_day)                                  as year,
    quarter(date_day)                               as quarter,
    month(date_day)                                 as month,
    to_char(date_day, 'YYYY-MM')                    as year_month,
    monthname(date_day)                             as month_name,
    date_trunc('month', date_day)::date             as month_start,
    weekofyear(date_day)                            as iso_week,
    dayofweekiso(date_day)                          as iso_day_of_week,
    dayofweekiso(date_day) in (6, 7)                as is_weekend
from days
