# Regional reporter roles for row access by region (Phase 3 security).
#
# Each regional role inherits REPORTER_<ENV> (same tables, same warehouse), and the row access
# policy that dbt attaches to the spend fact filters by CURRENT_ROLE(): REPORTER_EMEA_DEV sees only
# EMEA company codes. The policies, the masking of bank details and the role → region mapping are
# owned by TRANSFORMER_<ENV> in schema GOVERNANCE (dbt), because the owner of a policy and of the
# table may attach it without any account-level APPLY privilege.

locals {
  regions = ["EMEA", "AMER", "APAC"]
  regional_roles = merge([for env, e in local.envs : {
    for r in local.regions : "REPORTER_${r}_${upper(env)}" => { env = env, region = r }
  } if contains(var.security_envs, env)]...)
}

resource "snowflake_account_role" "regional" {
  for_each = local.regional_roles
  name     = each.key
  comment  = "Reads ${local.envs[each.value.env].database} marts, ${each.value.region} rows only (row access policy)"
}

resource "snowflake_grant_account_role" "regional_inherits_reporter" {
  for_each         = local.regional_roles
  role_name        = snowflake_account_role.fn["REPORTER_${upper(each.value.env)}"].name
  parent_role_name = snowflake_account_role.regional[each.key].name
}

resource "snowflake_grant_account_role" "regional_to_sysadmin" {
  for_each         = local.regional_roles
  role_name        = snowflake_account_role.regional[each.key].name
  parent_role_name = "SYSADMIN"
}

# Dev only: SVC_DBT may switch to a dev reporter role, so the security tests can prove what a
# reporter sees (masked IBAN, own region only). Test and prod reporter roles are never given to it.
resource "snowflake_grant_account_role" "dbt_dev_reporters" {
  for_each  = toset(concat(["REPORTER_DEV"], [for r in local.regions : "REPORTER_${r}_DEV"]))
  role_name = each.key
  user_name = snowflake_service_user.dbt.name
  depends_on = [
    snowflake_account_role.fn,
    snowflake_account_role.regional,
  ]
}
