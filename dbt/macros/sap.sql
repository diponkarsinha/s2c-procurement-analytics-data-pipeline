{#- SAP CSV numbers use a decimal comma ("10084,12"). TRY_ returns null instead of failing;
    the contract check upstream already guarantees they parse. -#}
{% macro sap_decimal(column, scale=4) -%}
    try_to_decimal(replace({{ column }}, ',', '.'), 18, {{ scale }})
{%- endmacro %}

{#- Ariba sends booleans as true/false, "true", "Y"/"N" (rule ARC_AUTORENEW_STYLE). -#}
{% macro to_boolean_any(column) -%}
    case upper(trim({{ column }}::varchar))
        when 'Y' then true when 'TRUE' then true
        when 'N' then false when 'FALSE' then false
    end
{%- endmacro %}

{#- Amount in EUR with the monthly average rate (1 EUR = rate x currency).
    Falls back to the latest earlier month when the month has no rate (rule POI_FX_AVAILABLE). -#}
{% macro to_eur(amount, currency, rate) -%}
    case when {{ currency }} = '{{ var("reporting_currency") }}' then {{ amount }}
         else {{ amount }} / nullif({{ rate }}, 0) end
{%- endmacro %}
