variable "name_prefix" {
  type = string
}

variable "table_name" {
  type = string
}

variable "table_arn" {
  type = string
}

variable "user_pool_arn" {
  type = string
}

variable "lambdas_dir" {
  type = string
}

variable "stage_name" {
  type    = string
  default = "v1"
}