env                 = "dev"
subscription_guards = true
run_api             = true # mock Ariba API: Flex Consumption, idle costs nothing
policy_excluded_rgs = ["AWPROJECT"]
create_sql_source   = true
run_eventhub        = false # switch on only for the live risk stream test (about 0.12 EUR an hour)
