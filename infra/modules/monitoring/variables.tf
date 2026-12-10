variable "name_prefix" {
  type = string
}

variable "function_names" {
  type = map(string)
}

variable "rest_api_name" {
  type = string
}

variable "stage_name" {
  type = string
}

variable "table_name" {
  type = string
}

variable "alert_email" {
  type    = string
  default = ""
}