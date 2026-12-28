variable "name" {
  description = "Short name used in every resource name."
  type        = string
  default     = "homelab"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,18}[a-z0-9]$", var.name))
    error_message = "Use 3 to 20 lowercase letters, digits or hyphens, starting with a letter and not ending with a hyphen."
  }
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "swedencentral"
}

variable "vnet_cidr" {
  description = "Address range of the virtual network. Must not overlap 10.0.0.0/16 (services) or 10.244.0.0/16 (pods), the AKS defaults."
  type        = string
  default     = "10.10.0.0/16"

  validation {
    condition     = can(cidrhost(var.vnet_cidr, 0))
    error_message = "Must be a valid CIDR range, such as 10.10.0.0/16."
  }
}

variable "node_subnet_cidr" {
  description = "Address range of the node subnet, inside vnet_cidr."
  type        = string
  default     = "10.10.0.0/24"

  validation {
    condition     = can(cidrhost(var.node_subnet_cidr, 0))
    error_message = "Must be a valid CIDR range, such as 10.10.0.0/24."
  }
}

variable "kubernetes_version" {
  description = "Kubernetes version, such as 1.34. Null uses the AKS default."
  type        = string
  default     = null
}

variable "node_vm_size" {
  description = "VM size of the nodes. AKS asks for at least 4 vCPUs and 4 GB of memory in the system pool and does not support B-series there."
  type        = string
  default     = "Standard_D4als_v6"

  validation {
    condition     = startswith(var.node_vm_size, "Standard_") && !startswith(var.node_vm_size, "Standard_B")
    error_message = "Must be a full size name such as Standard_D4als_v6, and not a B-series size."
  }
}

variable "node_count" {
  description = "Number of nodes. One is enough for the demo."
  type        = number
  default     = 1

  validation {
    condition     = contains([1, 2, 3], var.node_count)
    error_message = "Must be 1, 2 or 3, to keep the cost down."
  }
}

variable "api_server_authorized_ip_ranges" {
  description = "CIDR ranges allowed to reach the Kubernetes API, such as your own address with /32. Empty allows any address, still with an Entra ID login."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for range in var.api_server_authorized_ip_ranges : can(cidrhost(range, 0))])
    error_message = "Every entry must be a valid CIDR range."
  }
}

variable "gitops_repo_url" {
  description = "Git repository that Argo CD follows."
  type        = string
  default     = "https://github.com/liapkin/homelab-gitops.git"
}

variable "gitops_repo_path" {
  description = "Path in the repository that holds the Argo CD applications."
  type        = string
  default     = "gitops/apps"
}

variable "gitops_repo_revision" {
  description = "Branch, tag or commit that Argo CD follows."
  type        = string
  default     = "main"
}
