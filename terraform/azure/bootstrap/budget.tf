# Covers the whole subscription. AKS puts the nodes, disks and load balancer in
# a resource group of its own, which a budget on our group would miss.
resource "azurerm_consumption_budget_subscription" "this" {
  name            = "budget-homelab"
  subscription_id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  amount          = var.budget_amount
  time_grain      = "Monthly"

  time_period {
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", plantimestamp())
  }

  notification {
    operator       = "GreaterThanOrEqualTo"
    threshold      = 50
    threshold_type = "Actual"
    contact_emails = [var.budget_alert_email]
  }

  notification {
    operator       = "GreaterThanOrEqualTo"
    threshold      = 100
    threshold_type = "Forecasted"
    contact_emails = [var.budget_alert_email]
  }

  # Otherwise the budget would be replaced every month.
  lifecycle {
    ignore_changes = [time_period]
  }
}
