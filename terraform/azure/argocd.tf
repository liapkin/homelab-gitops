# Grafana reads its login from this secret (gitops/monitoring/values.yaml).
# Created here and not in Git, so no password is ever committed.
resource "random_password" "grafana" {
  length  = 24
  special = false
}

resource "kubernetes_namespace_v1" "monitoring" {
  metadata {
    name = "monitoring"
  }

  # Explicit, so that destroy removes this before the cluster.
  depends_on = [azurerm_kubernetes_cluster.this]
}

resource "kubernetes_secret_v1" "grafana" {
  metadata {
    name      = "grafana-admin"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }

  data = {
    admin-user     = "admin"
    admin-password = random_password.grafana.result
  }
}

resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "10.20.14"
  timeout          = 600

  values = [yamlencode({
    dex           = { enabled = false }
    notifications = { enabled = false }
  })]

  depends_on = [
    azurerm_kubernetes_cluster.this,
    kubernetes_secret_v1.grafana,
  ]
}

# A second release, because Kubernetes only knows the Application type once the
# first one has installed it. Helm, unlike kubernetes_manifest, does not look
# the type up while planning, so a single apply is enough.
resource "helm_release" "root_app" {
  name       = "root"
  namespace  = helm_release.argocd.namespace
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.10"

  values = [yamlencode({
    applications = {
      root = {
        namespace = helm_release.argocd.namespace
        project   = "default"
        source = {
          repoURL        = var.gitops_repo_url
          targetRevision = var.gitops_repo_revision
          path           = var.gitops_repo_path
          helm = {
            valuesObject = {
              repoURL  = var.gitops_repo_url
              revision = var.gitops_repo_revision
            }
          }
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = helm_release.argocd.namespace
        }
        syncPolicy = {
          automated = {
            prune    = true
            selfHeal = true
          }
        }
      }
    }
  })]
}
