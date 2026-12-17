{#- After every run: one row per data test in AUDIT.DQ_RESULTS (rule_id, severity, failed rows, reason).
    MERGE on (run_id, test_name), so re-running the hook does not duplicate rows.
    rule_id and reason come from the test's meta (see docs/dq_rules_phase1.md). -#}
{% macro sql_str(value) -%}
    '{{ (value or '') | string | replace("'", "''") }}'
{%- endmacro %}

{% macro log_dq_results(results) %}
  {%- if execute -%}
    {%- set rows = [] -%}
    {%- for r in results if r.node.resource_type == 'test' -%}
      {%- set meta = r.node.config.meta or {} -%}
      {%- set reason = ((meta.get('reason', '') ~ ' ' ~ (r.message or '')) | trim)[:900] -%}
      {%- do rows.append(
        '(' ~ sql_str(invocation_id) ~ ', ' ~ sql_str(r.node.name) ~ ', ' ~ sql_str(meta.get('rule_id', r.node.name))
        ~ ', ' ~ sql_str(r.node.config.severity | lower) ~ ', ' ~ sql_str(r.status)
        ~ ', ' ~ (r.failures if r.failures is not none else 'null')
        ~ ', ' ~ sql_str(reason) ~ ', ' ~ sql_str(r.node.relation_name) ~ ')'
      ) -%}
    {%- endfor -%}
    {%- if rows -%}
      {%- set merge_sql -%}
        merge into {{ target.database }}.audit.dq_results t
        using (
            select column1 as run_id, column2 as test_name, column3 as rule_id, column4 as severity,
                   column5 as status, column6 as failed_rows, column7 as reason, column8 as failures_table
            from values {{ rows | join(', ') }}
        ) s
        on t.run_id = s.run_id and t.test_name = s.test_name
        when matched then update set status = s.status, failed_rows = s.failed_rows, reason = s.reason
        when not matched then insert (run_id, test_name, rule_id, severity, status, failed_rows, reason,
                                      failures_table, target, checked_at)
             values (s.run_id, s.test_name, s.rule_id, s.severity, s.status, s.failed_rows, s.reason,
                     s.failures_table, '{{ target.name }}', current_timestamp())
      {%- endset -%}
      {%- do run_query(merge_sql) -%}
      {{ log("dq_results: " ~ rows | length ~ " test results written to " ~ target.database ~ ".AUDIT.DQ_RESULTS", info=true) }}
    {%- endif -%}
  {%- endif -%}
{% endmacro %}

{#- Run at the start of every dbt run, so MART_PHASE1.DQ_RESULTS (a view on this table) can be
    built on the very first run, before any test has written a result. -#}
{% macro create_dq_results_table() %}
  {%- if execute -%}
    {%- do run_query(
        "create table if not exists " ~ target.database ~ ".audit.dq_results (
            run_id varchar, test_name varchar, rule_id varchar, severity varchar, status varchar,
            failed_rows number, reason varchar, failures_table varchar,
            target varchar, checked_at timestamp_ltz)"
    ) -%}
  {%- endif -%}
{% endmacro %}
