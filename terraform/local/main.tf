locals {
  # localhost port => NodePort inside the cluster
  ports = {
    8080 = 30080 # Argo CD
    8081 = 30081 # Budget Tracker, dev
    8082 = 30082 # Budget Tracker, prod
    8083 = 30083 # Grafana
  }
}

resource "kind_cluster" "this" {
  name           = var.cluster_name
  node_image     = var.node_image
  wait_for_ready = true

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"

      dynamic "extra_port_mappings" {
        for_each = local.ports
        content {
          host_port      = extra_port_mappings.key
          container_port = extra_port_mappings.value
          listen_address = "127.0.0.1"
        }
      }
    }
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
  values           = [file("${path.module}/argocd-values.yaml")]
}

# A separate release, because the Application type only exists once Argo CD is
# installed. From here on Argo CD manages everything under gitops/.
resource "helm_release" "root_app" {
  name       = "root"
  namespace  = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.10"
  depends_on = [helm_release.argocd, kubernetes_secret_v1.grafana]

  values = [yamlencode({
    applications = {
      root = {
        namespace = "argocd"
        project   = "default"
        source = {
          repoURL        = var.repo_url
          targetRevision = var.repo_revision
          path           = "gitops/apps"
          helm = { valuesObject = {
            repoURL  = var.repo_url
            revision = var.repo_revision
          } }
        }
        destination = { server = "https://kubernetes.default.svc", namespace = "argocd" }
        syncPolicy  = { automated = { prune = true, selfHeal = true } }
      }
    }
  })]
}

# Created here and not in Git, so no password is ever committed.
resource "random_password" "grafana" {
  length  = 24
  special = false
}

resource "kubernetes_namespace_v1" "monitoring" {
  metadata { name = "monitoring" }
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
