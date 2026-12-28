# Runbook

Commands use dev. For prod, use the namespace `budget-prod` and add `ENV=prod` to `make`.

## BudgetTrackerDown

The app has had no ready pod for a minute.

1. `make status`: is one environment down, or everything?
2. `kubectl -n budget-dev describe pod -l app.kubernetes.io/name=budget-tracker`. The events at the bottom usually give the reason:
   - `ErrImagePull`: the tag in `gitops/envs/dev.yaml` does not exist.
   - `OOMKilled`: the container reached its memory limit.
   - `Readiness probe failed`: the pod runs, but nginx cannot get an answer from the API.
3. `kubectl -n budget-dev logs deployment/budget -c api`
4. If it started with a deploy, revert that commit first and look for the cause afterwards.

## BudgetBackupStale

No successful backup for more than 26 hours.

1. `kubectl -n budget-dev get jobs`, then `kubectl -n budget-dev logs job/<name>` for the failed one.
2. Fix the cause, then run `make backup`.

After the laptop was off overnight, the missed backup runs by itself once the cluster is up.

## Restore the data

`make restore` puts the newest backup in place and restarts the app. Changes made after that backup are lost.

The last line should say `restored from backup`. Then open the app and check that the records are there.
