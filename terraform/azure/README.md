# Azure cluster

Runs the same applications as the local cluster, but on Azure Kubernetes Service (AKS). Nothing here is needed for the local setup.

> **Destroy the cluster after every session.** The node costs money for every hour it exists, whether you use it or not.

## What it creates

- `bootstrap/`: the storage that holds the Terraform state, and a monthly budget for the whole subscription with email alerts. You apply it once and leave it in place.
- This folder:
  - a resource group, a network and one subnet
  - an AKS cluster on the Free control plane tier, with one node
  - Argo CD, and the root application that points it at `gitops/apps`

Argo CD installs everything else from Git, including Grafana and the demo app.

## What costs money

The Free tier control plane has [no charge and no uptime guarantee](https://learn.microsoft.com/en-us/azure/aks/free-standard-pricing-tiers). These do cost money while they exist:

- [the node VM](https://azure.microsoft.com/en-us/pricing/details/virtual-machines/linux/), usually the largest part
- [disks](https://azure.microsoft.com/en-us/pricing/details/managed-disks/): one for the node, plus one for each volume the applications ask for
- [the load balancer](https://azure.microsoft.com/en-us/pricing/details/load-balancer/) and its [public IP address](https://azure.microsoft.com/en-us/pricing/details/ip-addresses/), which AKS uses for outgoing traffic
- [the state storage](https://azure.microsoft.com/en-us/pricing/details/storage/blobs/), a few small files that stay after a destroy

Check your region and VM size in the [pricing calculator](https://azure.microsoft.com/en-us/pricing/calculator/) first.

The budget only sends emails. It does not stop anything, and [cost data can be a day behind](https://learn.microsoft.com/en-us/azure/cost-management-billing/costs/tutorial-acm-create-budgets).

## Before you start

You need `terraform`, `az`, `kubectl` and [`kubelogin`](https://azure.github.io/kubelogin/install.html), which Terraform calls to sign in to the cluster. Your account must be Owner of the subscription, because the code assigns roles.

Log in, and tell Terraform which subscription to use:

```sh
az login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
```

## First time only: state storage and budget

From `terraform/azure`:

```sh
cd bootstrap
cp terraform.tfvars.example terraform.tfvars   # then fill it in
terraform init
terraform apply
terraform output -raw backend_config > ../backend.hcl
cd ..

terraform init -backend-config=backend.hcl
```

If the last command fails with a 403, wait a few minutes. The new role on the storage is not active yet.

Keep `bootstrap/terraform.tfstate`. It exists only on your machine.

## Each session

```sh
terraform plan -out=session.tfplan
terraform apply session.tfplan
```

The plan file contains secrets. Git ignores it. Delete it afterwards.

Connect to the cluster with the command from `terraform output -raw get_credentials_command`, then open Argo CD:

```sh
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

It is at https://localhost:8080, user `admin`. The browser warns about the certificate, which is self-signed. The Grafana password is in `terraform output -raw grafana_password`.

## Destroy

```sh
terraform state rm helm_release.root_app helm_release.argocd kubernetes_secret_v1.grafana kubernetes_namespace_v1.monitoring
terraform destroy
az group list -o table
```

The first command makes Terraform forget what is inside the cluster, because that disappears with it. Without it, destroy hangs on cleanup steps that nothing is left to run. It says so if one of them is already gone.

The last command should list neither `rg-homelab` nor a group starting with `MC_rg-homelab`. If one is still there, it is still costing money.

`bootstrap/` refuses to be destroyed, to protect the state. To remove it for good, first destroy the cluster, then delete the `rg-homelab-tfstate` resource group in the portal.

## If something fails

- **Quota error on the node:** new subscriptions often have a low vCPU limit per region and VM family. Ask for more, or set another `location` or `node_vm_size`.
- **A change that replaces the cluster**, such as a new `location`: destroy first, then apply. Terraform cannot plan the parts inside a cluster that is about to disappear.
