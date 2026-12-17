env                 = "dev"
subscription_guards = true
run_api             = true # mock Ariba API: Flex Consumption, idle costs nothing
policy_excluded_rgs = ["AWPROJECT"]
create_sql_source   = true
run_eventhub        = false # switch on only for a risk stream test (about 0.12 EUR an hour)

# Iceberg history: Snowflake may write to iceberg/ (bootstrap step 7 done 2026-12-17).
snowflake_iceberg_writer = true
