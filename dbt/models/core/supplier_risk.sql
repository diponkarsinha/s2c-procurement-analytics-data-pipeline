-- Current risk per golden supplier: weekly ESG and financial scores (batch) plus, when the
-- stream is set up, the latest risk event from STREAM.RISK_CURRENT (Snowpipe + stream + task).
-- The stream table is optional: without it the model still builds, with null event columns.
{%- set risk_current = adapter.get_relation(database=target.database, schema='stream', identifier='risk_current') %}

with esg as (
    select * from {{ ref('stg_risk__esg_scores') }}
),

{% if risk_current %}
events as (
    select
        upper(replace(vat_number, ' ', ''))     as vat_number,
        risk_level                              as event_risk_level,
        risk_score                              as event_risk_score,
        event_type                              as last_event_type,
        event_time                              as last_event_at
    from {{ risk_current }}
),
{% else %}
events as (
    select
        null::varchar as vat_number, null::varchar as event_risk_level, null::number as event_risk_score,
        null::varchar as last_event_type, null::timestamp_tz as last_event_at
    where false
),
{% endif %}

suppliers as (
    select supplier_key, vat_number from {{ ref('dim_supplier') }}
)

select
    s.supplier_key,
    s.vat_number,
    esg.financial_risk,
    esg.paydex,
    esg.failure_score,
    esg.ecovadis_score,
    esg.esg_medal,
    esg.assessed_date                               as esg_assessed_date,
    esg.next_review_due                             as esg_next_review_due,
    ev.event_risk_level,
    ev.event_risk_score,
    ev.last_event_type,
    ev.last_event_at,
    esg.vat_number is not null                      as has_esg_assessment,
    coalesce(
        esg.financial_risk >= {{ var('high_financial_risk') }}
        or esg.ecovadis_score < {{ var('low_ecovadis_score') }}
        or ev.event_risk_level = 'HIGH',
        false
    )                                               as is_high_risk
from suppliers as s
left join esg on s.vat_number = esg.vat_number
left join events as ev on s.vat_number = ev.vat_number
