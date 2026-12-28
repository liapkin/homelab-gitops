SHELL := /bin/bash
export KIND_EXPERIMENTAL_PROVIDER = podman

TF       = terraform -chdir=terraform/local
KUBECTL  = kubectl --context kind-homelab
REGISTRY = ghcr.io/liapkin/homelab-gitops
TAG      = $(shell app/tag.sh)
ENV     ?= dev
# Rootless Podman needs its own systemd scope to be allowed to limit resources.
SCOPE    = systemd-run --scope --user -q -p Delegate=yes

.DEFAULT_GOAL := help
.PHONY: help up down status passwords images load backup restore check

help: ## List the commands
	@grep -E '^[a-z]+:.*##' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

up: ## Create the cluster and everything in it
	@[ $$(cat /proc/sys/fs/inotify/max_user_instances) -ge 512 ] || echo "WARNING: inotify limit is low, Prometheus may not start. See README, Requirements."
	$(TF) init -input=false
	$(SCOPE) $(TF) apply

# Terraform first forgets what is inside the cluster, because that disappears with
# it. Removing it piece by piece hangs: Argo CD and Prometheus have cleanup steps
# that nothing is left to run.
down: ## Delete the cluster, including its data
	@read -rp "Delete the cluster and all data in it? Type yes: " a && [ "$$a" = yes ]
	$(TF) state list | grep -E '^(helm_release|kubernetes_)' | xargs -r $(TF) state rm
	$(TF) destroy -auto-approve

status: ## Show what Argo CD runs and whether it is healthy
	@$(KUBECTL) -n argocd get applications
	@$(KUBECTL) get pods -A | grep -E 'NAMESPACE|budget|monitoring'

passwords: ## Print the Argo CD and Grafana passwords (user: admin)
	@echo "Argo CD  $$($(KUBECTL) -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
	@echo "Grafana  $$($(TF) output -raw grafana_password)"

images: ## Build both images on this machine
	@[ -d .build/src ] || git clone -q https://github.com/liapkin/wallet-budget.git .build/src
	git -C .build/src fetch -q && git -C .build/src checkout -q $$(cat app/SOURCE_REF)
	for i in api web; do podman build --ignorefile app/Dockerfile.dockerignore -f app/Dockerfile \
	  --build-context packaging=app --target $$i -t $(REGISTRY)/budget-$$i:$(TAG) .build/src || exit 1; done

load: images ## Build the images and put them in the cluster without a registry
	set -o pipefail; for i in api web; do podman save -q $(REGISTRY)/budget-$$i:$(TAG) | \
	  podman exec -i homelab-control-plane ctr -n k8s.io images import - || exit 1; done

backup: ## Back up now (ENV=dev or prod)
	@j=backup-$$(date +%s); $(KUBECTL) -n budget-$(ENV) create job --from=cronjob/budget-backup $$j && \
	  $(KUBECTL) -n budget-$(ENV) wait --for=condition=complete job/$$j --timeout=60s && $(KUBECTL) -n budget-$(ENV) logs job/$$j

restore: ## Replace the data with the newest backup (ENV=dev or prod)
	@j=restore-$$(date +%s); $(KUBECTL) -n budget-$(ENV) create job --from=cronjob/budget-restore $$j && \
	  $(KUBECTL) -n budget-$(ENV) wait --for=condition=complete job/$$j --timeout=60s && $(KUBECTL) -n budget-$(ENV) logs job/$$j
	@$(KUBECTL) -n budget-$(ENV) rollout restart deployment/budget
	@$(KUBECTL) -n budget-$(ENV) rollout status deployment/budget --timeout=90s
	@$(KUBECTL) -n budget-$(ENV) logs deployment/budget -c seed

check: ## Check the chart, the Argo CD apps, the alerts and the Terraform
	helm lint --quiet charts/budget-tracker --set images.tag=check
	set -o pipefail; for e in dev prod; do helm template budget charts/budget-tracker -f gitops/envs/$$e.yaml | \
	  podman run -q --rm -i ghcr.io/yannh/kubeconform:v0.8.0 -strict -summary || exit 1; done
	helm template apps gitops/apps > /dev/null
	mkdir -p .build && cat tests/alerts.yaml > .build/alerts.yaml
	python3 -c 'import yaml; yaml.safe_dump(yaml.safe_load(open("gitops/monitoring/values.yaml"))["additionalPrometheusRulesMap"]["budget"], open(".build/rules.yaml", "w"))'
	podman run -q --rm -v ./.build:/t:ro,z -w /t --entrypoint promtool quay.io/prometheus/prometheus:v3.5.0 test rules alerts.yaml
	terraform fmt -check -recursive terraform
	$(TF) init -backend=false -input=false > /dev/null && $(TF) validate
