provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers unless told to.
  resource_providers_to_register = [
    "Microsoft.Compute",
    "Microsoft.ContainerService",
    "Microsoft.ManagedIdentity",
    "Microsoft.Network",
    "Microsoft.Storage",
  ]
}

# Both providers below need a cluster that the first apply has yet to create.
# That works because planning a new Helm release, namespace or secret never
# contacts the cluster, and by the time they are applied the address is known.
# Resources that do contact it while planning, such as kubernetes_manifest,
# must not be added here.
#
# Tokens come from kubelogin at the moment of use, so none ends up in the state.
locals {
  cluster_host = azurerm_kubernetes_cluster.this.kube_config[0].host
  cluster_ca   = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate)

  cluster_exec = {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "kubelogin"
    args = [
      "get-token",
      "--login", "azurecli",
      # Fixed ID of the AKS server application, the same in every tenant.
      "--server-id", "6dae42f8-4368-4678-94ff-3960e28e3630",
    ]
  }
}

provider "helm" {
  kubernetes = {
    host                   = local.cluster_host
    cluster_ca_certificate = local.cluster_ca
    exec                   = local.cluster_exec
  }
}

provider "kubernetes" {
  host                   = local.cluster_host
  cluster_ca_certificate = local.cluster_ca

  exec {
    api_version = local.cluster_exec.api_version
    command     = local.cluster_exec.command
    args        = local.cluster_exec.args
  }
}
