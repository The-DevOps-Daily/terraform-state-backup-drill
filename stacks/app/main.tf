# App stack. S3 backend on a local S3-compatible server (SeaweedFS).
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
  }
  backend "s3" {
    bucket                      = "tfstate"
    key                         = "app/terraform.tfstate"
    region                      = "us-east-1"
    endpoints                   = { s3 = "http://127.0.0.1:8333" }
    use_path_style              = true
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    use_lockfile                = true
  }
}

variable "services" {
  type    = number
  default = 900
}

variable "generation" {
  type    = number
  default = 0
}

# The app reads the network stack's outputs straight from its state file.
data "terraform_remote_state" "network" {
  backend = "local"
  config = {
    path = "${path.module}/../network/terraform.tfstate"
  }
}

# Generated secrets end up in the state in plain text, like most real stacks.
resource "random_password" "db" {
  for_each = toset(["orders", "billing", "auth"])
  length   = 32
  special  = false
}

resource "terraform_data" "service" {
  count = var.services
  input = {
    name     = format("app-%04d", count.index)
    image    = format("registry.internal.test/app-%04d:1.%d", count.index, count.index % 7)
    replicas = count.index % 97 == var.generation % 97 ? 3 : 2
    endpoint = data.terraform_remote_state.network.outputs.api_endpoint
  }
}

resource "terraform_data" "egress_rule" {
  input = {
    allowed_cidrs = data.terraform_remote_state.network.outputs.egress_cidrs
  }
}

output "db_password_ids" {
  value = { for k, v in random_password.db : k => v.id }
}
