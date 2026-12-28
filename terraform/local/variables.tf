variable "cluster_name" {
  type    = string
  default = "homelab"
}

variable "node_image" {
  description = "Kubernetes version of the cluster. Null uses the one built into the kind provider."
  type        = string
  default     = null
}

variable "repo_url" {
  description = "Git repository Argo CD follows"
  type        = string
  default     = "https://github.com/liapkin/homelab-gitops.git"
}

variable "repo_revision" {
  type    = string
  default = "main"
}
