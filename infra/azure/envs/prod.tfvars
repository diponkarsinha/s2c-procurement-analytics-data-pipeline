env                 = "prod"
subscription_guards = false
sql_source_server   = "sql-s2c-mocksource.database.windows.net"

# Iceberg history: Snowflake may write to iceberg/ (external volume from bootstrap step 7).
snowflake_iceberg_writer = true
