# Break it, then fix it

One exercise per part. Try to find the cause before opening the answer. Everything here happens in dev and can be undone.

## 1. Containers

A container should be able to do very little. Try to write a file in the running app:

```sh
kubectl -n budget-dev exec deployment/budget -c api -- touch /app/server/hello
```

Why does it fail, and where can the app still write?

<details><summary>Answer</summary>

`readOnlyRootFilesystem: true` in the chart makes the whole image read-only. Only the volume at `/app/data` is writable. Someone who breaks into the app cannot change its code or install tools.

</details>

## 2. Kubernetes

In `charts/budget-tracker/values.yaml`, set the memory limit of `api` to `20Mi`, and its memory request to `20Mi` too. Commit and push. Then find out what happens to the pod and why.

<details><summary>Answer</summary>

`kubectl -n budget-dev describe pod -l app.kubernetes.io/name=budget-tracker` shows a container that is killed and restarted, with the reason `OOMKilled` or exit code 137. The kernel stops a process that goes over its memory limit. The request is what the scheduler reserves, the limit is what the kernel enforces. Revert the commit to fix it. This change reaches prod as well, because both use the same chart. How would you stop that from happening?

</details>

## 3. Argo CD

Change something by hand, behind Git's back:

```sh
kubectl -n budget-dev scale deployment/budget --replicas=0
kubectl -n budget-dev get deployment budget --watch
```

<details><summary>Answer</summary>

Argo CD sets it back to one within seconds, because `selfHeal` is on and Git says one. Next, put a tag that does not exist in `gitops/envs/dev.yaml`, push, watch it fail in Argo CD, then use `git revert`.

</details>

## 4. Terraform

Delete something Terraform made, then ask it what it thinks:

```sh
kubectl -n monitoring delete secret grafana-admin
terraform -chdir=terraform/local plan
```

<details><summary>Answer</summary>

Terraform compares its state with the real cluster and plans to create one secret. `make up` puts it back, with the same password, because the password itself is stored in the state. That is also why the state file must never be committed.

</details>

## 5. Operations

Delete all records, and get them back:

```sh
make backup
kubectl -n budget-dev exec deployment/budget -c api -- node -e '
  const { DatabaseSync } = require("node:sqlite");
  new DatabaseSync("/app/data/demo.db").exec("DELETE FROM records")'
```

Reload http://localhost:8081, then use the [runbook](runbook.md). Afterwards, write down in a few lines what happened, how you noticed, how you fixed it, and what would have caught it sooner.

<details><summary>Answer</summary>

`make restore`. No alert fired, because the app was healthy the whole time: it was correctly showing an empty database. "Is it up?" and "is it right?" are different questions, and only the first one is monitored here.

</details>
