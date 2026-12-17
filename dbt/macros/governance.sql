{#-
  Data protection in Snowflake, owned by TRANSFORMER_<ENV> in schema GOVERNANCE.

  Why owned by TRANSFORMER: Snowflake lets the owner of a policy attach it to a table the same
  role owns, without the account-level APPLY MASKING POLICY / APPLY ROW ACCESS POLICY privileges
  (only ACCOUNTADMIN can grant those). dbt builds the tables, so dbt can protect them right after.

  Tag-based masking (a policy bound to the PII tag) would need APPLY MASKING POLICY on the account.
  Here the PII tag is set for discovery (TAG_REFERENCES) and the policy is attached to each
  column marked `meta: {pii: true}` in the model's yml. Same effect, no account-level grant.

  Every table rebuild (create or replace) drops its policies, so they are attached again in a
  post-hook on every run. Both hooks are idempotent.
-#}

{% macro governance_schema() -%}
    {{ target.database }}.governance
{%- endmacro %}

{% macro builder_role() -%}
    TRANSFORMER_{{ target.name | upper }}
{%- endmacro %}

{# Creates the tag and both policies if missing, and keeps the policy bodies current. #}
{% macro create_governance_objects() %}
    {% set gov = governance_schema() %}
    {% set mask_body %}
        case
            when current_role() = '{{ builder_role() }}' then val
            when val is null then null
            else '****' || right(val, 4)
        end
    {% endset %}
    {% set rap_body %}
        current_role() = '{{ builder_role() }}'
        or exists (
            select 1
            from {{ gov }}.region_access as ra
            inner join {{ gov }}.company_codes as cc
                on ra.region in (cc.region, 'ALL')
            where cc.company_code = company_code_arg
              and ra.role_base || '_{{ target.name | upper }}' = current_role()
        )
    {% endset %}
    {% do run_query("create schema if not exists " ~ gov) %}
    {#- The policy body is checked when it is created, so the two mapping tables are built first,
        from the vars company_codes and region_access in dbt_project.yml. -#}
    {% set cc_rows = [] %}
    {% for r in var('company_codes') %}{% do cc_rows.append("('" ~ r | join("', '") ~ "')") %}{% endfor %}
    {% set ra_rows = [] %}
    {% for r in var('region_access') %}{% do ra_rows.append("('" ~ r | join("', '") ~ "')") %}{% endfor %}
    {% do run_query("create or replace table " ~ gov ~ ".company_codes (company_code varchar, company_name varchar, country_code varchar, region varchar) as select * from values " ~ cc_rows | join(", ")) %}
    {% do run_query("create or replace table " ~ gov ~ ".region_access (role_base varchar, region varchar) as select * from values " ~ ra_rows | join(", ")) %}
    {% do run_query("create tag if not exists " ~ gov ~ ".pii comment = 'Personal or payment data; masked for everyone except the builder role'") %}
    {% do run_query("create masking policy if not exists " ~ gov ~ ".mask_pii_string as (val varchar) returns varchar -> " ~ mask_body) %}
    {% do run_query("alter masking policy " ~ gov ~ ".mask_pii_string set body -> " ~ mask_body) %}
    {% do run_query("create row access policy if not exists " ~ gov ~ ".rap_company_region as (company_code_arg varchar) returns boolean -> " ~ rap_body) %}
    {% do run_query("alter row access policy " ~ gov ~ ".rap_company_region set body -> " ~ rap_body) %}
{% endmacro %}

{# Post-hook: mask and tag every column with meta pii: true. #}
{% macro protect_pii_columns() %}
    {% if execute %}
        {% set gov = governance_schema() %}
        {% for name, col in model.columns.items() if (col.meta or {}).get('pii') or (col.config.meta or {}).get('pii') %}
            {% do run_query("alter table " ~ this ~ " modify column " ~ name ~ " set masking policy " ~ gov ~ ".mask_pii_string force") %}
            {% do run_query("alter table " ~ this ~ " modify column " ~ name ~ " set tag " ~ gov ~ ".pii = 'payment'") %}
        {% endfor %}
    {% endif %}
{% endmacro %}

{# Post-hook: every mart table with a company_code column gets the region row access policy.
   The columns are read from the built table, not from the yml, so an undocumented column is not missed. #}
{% macro secure_by_region() %}
    {% if execute and model.config.materialized in ('table', 'incremental')
          and 'COMPANY_CODE' in adapter.get_columns_in_relation(this) | map(attribute='name') | map('upper') | list %}
        {% set gov = governance_schema() %}
        {% do run_query("alter table " ~ this ~ " drop all row access policies") %}
        {% do run_query("alter table " ~ this ~ " add row access policy " ~ gov ~ ".rap_company_region on (company_code)") %}
    {% endif %}
{% endmacro %}
