provider "azurerm" {
  features {}

  # The service principal only has Contributor on the application resource
  # group, so it cannot register resource providers. azure-bootstrap.sh
  # registers them once with your own (owner) account.
  resource_provider_registrations = "none"

  # Credentials come from ARM_CLIENT_ID, ARM_CLIENT_SECRET, ARM_TENANT_ID and
  # ARM_SUBSCRIPTION_ID, which Jenkins injects from its credential store.
}
