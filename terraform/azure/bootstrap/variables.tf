variable "location" {
  description = "Azure region for the state storage."
  type        = string
  default     = "swedencentral"
}

variable "resource_group_name" {
  description = "Resource group that holds only the Terraform state."
  type        = string
  default     = "rg-homelab-tfstate"
}

variable "budget_amount" {
  description = "Monthly budget for the subscription, in its billing currency. It sends alerts and does not stop anything."
  type        = number

  validation {
    condition     = var.budget_amount > 0
    error_message = "Must be greater than 0."
  }
}

variable "budget_alert_email" {
  description = "Address that receives the budget alerts."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.budget_alert_email))
    error_message = "Must be an email address."
  }
}
