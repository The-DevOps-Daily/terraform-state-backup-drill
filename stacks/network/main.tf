# Network stack. Local backend: the state file lives next to this config.
terraform {
  required_version = ">= 1.5.0"
}

variable "records" {
  type    = number
  default = 600
}

# Bumped by every scheduled apply so a few records change each time.
variable "generation" {
  type    = number
  default = 0
}

resource "terraform_data" "dns_record" {
  count = var.records
  input = {
    name  = format("svc-%04d.internal.test", count.index)
    type  = "A"
    value = format("10.20.%d.%d", floor(count.index / 250), count.index % 250 + 1)
    ttl   = count.index % 100 == var.generation % 100 ? 60 : 300
  }
}

resource "terraform_data" "egress_policy" {
  input = {
    allowed_cidrs = ["10.20.0.0/16", "192.0.2.0/24"]
  }
}

output "egress_cidrs" {
  value = terraform_data.egress_policy.output.allowed_cidrs
}

output "api_endpoint" {
  value = terraform_data.dns_record[0].output.name
}
