terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  backend "s3" {
    key          = "fargos/dev/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Proyecto      = "fargos-minimarkets"
      Entorno       = var.environment
      GestionadoPor = "terraform"
    }
  }
}

# Solo para AWS WAF de CloudFront (exige us-east-1)
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

  default_tags {
    tags = {
      Proyecto      = "fargos-minimarkets"
      Entorno       = var.environment
      GestionadoPor = "terraform"
    }
  }
}