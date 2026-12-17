env                 = "dev"
subscription_guards = true
policy_excluded_rgs = ["AWPROJECT"]
create_sql_source   = true
run_eventhub        = true # risk stream test: switch off right after (billed by the hour)
