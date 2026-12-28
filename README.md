# homelab-gitops

A small Kubernetes platform that runs on a laptop. One command creates the cluster, and from then on Git decides what runs in it. The app on top is [Budget Tracker](https://github.com/liapkin/wallet-budget) with demo data.

```mermaid
flowchart LR
  TF[Terraform] -->|creates| K[kind cluster]
  TF -->|installs| A[Argo CD]
  GH[This repo] -->|watched by| A
  CI[GitHub Actions] -->|build, scan, publish| R[(ghcr.io)]
  A --> D[budget-dev]
  A --> P[budget-prod]
  A --> M[Prometheus and Grafana]
  R -.->|images| D
  R -.->|images| P
```

## Run it

```sh
make up          # about two minutes, then the apps start
make play        # live view with experiments, http://localhost:8090
make passwords
make stop        # switch it off and keep the data, "make start" brings it back
make down        # delete it
```

| | |
|---|---|
| Argo CD | http://localhost:8080 |
| Budget Tracker, dev | http://localhost:8081 |
| Budget Tracker, prod | http://localhost:8082 |
| Grafana | http://localhost:8083 |

The user for Argo CD and Grafana is `admin`, and `make passwords` prints both passwords. `make` lists the other commands.

### Requirements

Linux with rootless Podman, Terraform, kubectl, kind and Helm. Prometheus also needs a higher limit on file watchers than most desktops have:

```sh
echo 'fs.inotify.max_user_instances = 512' | sudo tee /etc/sysctl.d/99-kind.conf
sudo sysctl --system
```

## Deploy a new version

1. Put the app's commit in `app/SOURCE_REF` and merge. GitHub Actions builds both images, scans them and publishes them.
2. Put the new tag (`app/tag.sh` prints it) in `gitops/envs/dev.yaml` and merge. Argo CD rolls it out within a minute or so.
3. When dev looks good, do the same in `gitops/envs/prod.yaml`.

To roll back, revert the commit.

## Layout

| Folder | Contents |
|---|---|
| `app/` | How the app is packaged into two images |
| `charts/budget-tracker/` | The Helm chart |
| `gitops/` | What Argo CD runs: the apps, the settings of each environment, monitoring |
| `terraform/local/` | The cluster and Argo CD |
| `terraform/azure/` | The same on Azure. Validated, but never applied so far |
| `playground/` | A local page that shows the cluster live and lets you break it |
| `docs/` | [What went wrong and why](docs/lessons.md), [runbook](docs/runbook.md), [exercises](docs/exercises.md) and [ideas](docs/ideas.md) |

## Decisions

- **One replica, with a short gap on every deploy.** The app stores its data in SQLite, which allows one writer. The old pod stops before the new one starts.
- **A Deployment, not a StatefulSet.** I started with a StatefulSet. In a test, a bad image tag left its pod stuck even after the commit was reverted. With a Deployment the same revert recovers by itself.
- **localhost only.** The app rejects any other host name, because it was written for one person on one machine. nginx and the API share a pod so that this rule stays in place.
- **Locked down containers.** They run as an ordinary user with a read-only file system and no Kubernetes credentials. Both namespaces refuse pods that ask for more.
- **Backups are checked when they are made.** Each copy is opened and counted before older ones are deleted. They sit on the same disk as the data, so they protect against mistakes, not against losing the laptop.
- **No passwords in Git.** Terraform generates the Grafana password. It is in the local state file, which Git ignores.

## Credits

Created with the help of [Claude Code](https://claude.com/claude-code) by Anthropic.
