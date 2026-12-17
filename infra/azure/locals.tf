locals {
  suffix = "s2c-${var.env}"

  tags = {
    project = "s2c"
    env     = var.env
    owner   = var.owner
    managed = "terraform"
  }
}
