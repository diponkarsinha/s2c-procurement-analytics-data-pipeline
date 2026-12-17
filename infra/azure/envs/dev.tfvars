env                 = "dev"
subscription_guards = true
run_api             = true # mock Ariba API: Flex Consumption, idle costs nothing
policy_excluded_rgs = ["AWPROJECT"]
create_sql_source   = true
run_eventhub        = true # live risk stream test 2026-12-17: switch off right after (about 0.12 EUR an hour)
