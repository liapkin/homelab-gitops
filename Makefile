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
.PHONY: help up down stop start status passwords play images load backup wipe restore check

help: ## List the commands
	@grep -E '^[a-z]+:.*##' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

up: ## Create the cluster and everything in it
	@[ $$(cat /proc/sys/fs/inotify/max_user_instances) -ge 512 ] || echo "WARNING: inotify limit is low, Prometheus may not start. See README, Requirements."
	$(TF) init -input=false
	$(SCOPE) $(TF) apply

NODE = homelab-control-plane

# The apps stop first. Told to stop all at once, the node runs out of time and is
# killed. Podman then reports an error on Ubuntu, because AppArmor does not let it
# end its network helper. The node has stopped by then, so check that instead.
stop: ## Switch the cluster off and keep its data
	podman exec $(NODE) systemctl stop kubelet
	podman exec $(NODE) sh -c 'crictl ps -q | xargs -r -n 1 -P 16 crictl stop -t 10 > /dev/null'
	-podman stop -t 45 $(NODE)
	@[ "$$(podman inspect -f '{{.State.Running}}' $(NODE))" = false ] && echo "The cluster is off. Its data is kept."

start: ## Switch the cluster on again
	@podman container exists $(NODE) || { echo "There is no cluster yet. Create it with: make up"; exit 1; }
	$(SCOPE) podman start $(NODE)
	@echo "Waiting for the apps, about half a minute"
	@for i in $$(seq 1 60); do curl -sf -m 2 -o /dev/null localhost:8081/api/meta && curl -sf -m 2 -o /dev/null localhost:8082/api/meta \
	  && echo "The cluster is on." && exit 0; sleep 2; done; echo "Not ready after two minutes, see: make status"; exit 1

# Not "terraform destroy": it takes the cluster apart piece by piece and hangs on
# cleanup steps that nothing is left to run. This also works when the cluster is
# already gone. The Grafana password stays in the state and is used again.
down: ## Delete the cluster, including its data
	@read -rp "Delete the cluster and all data in it? Type yes: " a && [ "$$a" = yes ]
	-@$(MAKE) --no-print-directory stop
	kind delete cluster --name homelab
	$(TF) state list | grep -v '^random_' | xargs -r $(TF) state rm

status: ## Show what Argo CD runs and whether it is healthy
	@$(KUBECTL) -n argocd get applications
	@$(KUBECTL) get pods -A | grep -E 'NAMESPACE|budget|monitoring'

passwords: ## Print the Argo CD and Grafana passwords (user: admin)
	@echo "Argo CD  $$($(KUBECTL) -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
	@echo "Grafana  $$($(TF) output -raw grafana_password)"

play: ## Open a live view of the cluster, with experiments to try
	@python3 playground/server.py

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
	  $(KUBECTL) -n budget-$(ENV) wait --for=condition=complete job/$$j --timeout=60s; ok=$$?; $(KUBECTL) -n budget-$(ENV) logs job/$$j; exit $$ok

wipe: ## Delete all records, to practise a restore (dev only)
	@$(KUBECTL) -n budget-dev exec deployment/budget -c api -- node -e \
	  'const { DatabaseSync } = require("node:sqlite"); new DatabaseSync("/app/data/demo.db").exec("DELETE FROM records")'
	@$(KUBECTL) -n budget-dev delete pod -l app.kubernetes.io/name=budget-tracker # the app also keeps records in memory

restore: ## Replace the data with the newest backup (ENV=dev or prod)
	@j=restore-$$(date +%s); $(KUBECTL) -n budget-$(ENV) create job --from=cronjob/budget-restore $$j && \
	  $(KUBECTL) -n budget-$(ENV) wait --for=condition=complete job/$$j --timeout=60s; ok=$$?; $(KUBECTL) -n budget-$(ENV) logs job/$$j; exit $$ok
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
