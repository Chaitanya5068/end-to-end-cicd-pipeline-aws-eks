terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

locals {
  oidc_issuer = trimprefix(var.oidc_issuer_url, "https://")
}
