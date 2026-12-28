# What went wrong, and why

Everything here really happened while this project was being built, roughly in this order.

## The web image did not build

**What happened:** The build stopped with `Cannot find module config/seed-config.example.json`.

**Why:** The Dockerfile copied only the folders the web app seemed to need. One of its files imports a config file from outside those folders. On a laptop that works, because the whole repository is there.

**Fix:** Copy that one file as well.

**Lesson:** A container has only what you copy into it. A clean build is a good way to find hidden dependencies.

## The first images had serious security holes

**What happened:** The scan found four critical problems in nginx, and more in the system packages. The base image was a current "stable" one.

**Why:** A base image is a snapshot. Fixes released after it was built are not in it. This nginx base was a few releases behind. Upgrading its packages fixed everything except nginx itself.

**Fix:** Switch to the official nginx image, which already had the fixed release, and upgrade the system packages during the build. One finding is left in a library of the app. It is listed in `.trivyignore.yaml` with an expiry date, so it cannot be forgotten.

**Lesson:** "Stable" and "latest" do not mean patched. Scan the image you actually ship.

## Prometheus kept crashing with "too many open files"

**What happened:** Prometheus restarted again and again. The message suggests open files, but those were fine.

**Why:** Linux also limits how many file watchers (inotify instances) one user may have. Ubuntu allows 128. With kind on rootless Podman, the whole cluster runs as your user, so it shares that limit with the desktop.

**Fix:** Raise the limit to 512. It is a setting of the computer itself, so nothing inside the cluster can change it.

**Lesson:** An error message names the symptom. Containers share the kernel, and its limits, with the host.

## A healthy app was "Progressing" forever

**What happened:** The app worked, but Argo CD never marked it as healthy.

**Why:** The backup volume was still `Pending`. The storage in kind creates a volume only when a pod first uses it, and the first backup had not run yet.

**Fix:** Tell Argo CD to leave that one volume out of the health check.

**Lesson:** Find out what a status is waiting for before trying to fix the app. Here nothing was broken.

## Reverting a bad deploy did not bring the app back

**What happened:** A test deployed an image that does not exist, then reverted the commit. Argo CD applied the revert, but the pod kept trying to pull the bad image.

**Why:** The app was a StatefulSet. By default it waits for a pod to become ready before replacing it. This pod could never become ready, so the fix never reached it. Kubernetes documents this behaviour.

**Fix:** Use a Deployment that stops the old pod before it starts the new one. In the same test, the app was back 6 seconds after the revert.

**Lesson:** A rollback is a feature, so test it. Without this test, the first real bad deploy would have found the problem.

## Deleting the cluster hung

**What happened:** `terraform destroy` was still waiting when it was stopped after 100 seconds.

**Why:** Terraform waited for the `monitoring` namespace to empty. One resource in it had a finalizer, a note that says "do not delete me until my controller has cleaned up". That controller had already been deleted.

**Fix:** Do not take the cluster apart piece by piece. Delete it as a whole, and everything inside goes with it.

**Lesson:** The order of deletion matters as much as the order of creation. When something is stuck in `Terminating`, look at its finalizers.

## The fix for that failed too

**What happened:** On the next try Podman reported an error while removing the cluster, although the cluster was gone afterwards. From then on both `make down` and `make up` failed, because Terraform was looking for a cluster that no longer existed.

**Why:** Terraform trusts its state file. The state still listed the cluster, and this provider stops with an error when it cannot find it. The Podman error itself is explained below, under "Switching the cluster off".

**Fix:** `make down` now stops the cluster, deletes it with kind, and then clears it from the state. That also works when the cluster is already gone.

**Lesson:** Cleanup should be safe to run twice. State and reality can drift apart, and you need a way back.

## A safety check that checked nothing

**What happened:** Before the first commit, a search for passwords and private data printed no matches. It had not searched at all: an option was in the wrong place and the command stopped with an error.

**Why:** "No matches" and "did not run" look almost the same when you only expect silence.

**Fix:** Correct the command and run it again, before anything was pushed. That time it did search, and found nothing.

**Lesson:** Make sure a check can fail before you trust it when it passes.

## The budget alert would have deleted itself

**What happened:** Found in review, not by running it. The Azure cost alert was created together with the cluster, so destroying the cluster would also have removed the alert.

**Why:** Cost data can arrive a day late. The alert has to outlive the thing it is watching.

**Fix:** Create it with the permanent part, next to the state storage.

**Lesson:** Group resources by how long they should live, not only by what they are about.

## Every restart took 30 seconds too long

**What happened:** The playground's event feed showed a gap of 30 seconds during a restore, between "Stopping" and the new pod. An earlier test had already printed a warning about it, which was overlooked.

**Why:** To stop a pod, Kubernetes sends the main process a signal and waits up to 30 seconds before killing it. Linux ignores that signal for the first process in a container, unless the program handles it. The app does not.

**Fix:** Start the app through `tini`, a tiny program that takes the first place and passes signals on.

**Lesson:** When something always takes exactly 30 seconds, look for a timeout. And read the warnings.

## The data was deleted, but the app still showed it

**What happened:** After all records were deleted, the database held 0 and the app still reported 885.

**Why:** The app keeps query results in memory and clears them when it changes the data itself. The test changed the database directly, so the app never knew.

**Fix:** `make wipe` now also restarts the app.

**Lesson:** Check at the source. A cache can make a system look healthy after the data behind it is gone.

## A rejected backup could still be restored

**What happened:** A backup of an empty database failed its check, as it should. But the bad copy stayed in the folder as the newest file, and a restore always took the newest file.

**Why:** The copy got its final name before it was checked. A failed check stopped the job, but it did not take the file out of the list.

**Fix:** The copy gets a temporary name first and its real name only after the check. The restore now also checks each backup and takes the newest good one.

**Lesson:** Give a file its real name last. And test the failure path of a backup, not only the day when everything works.

## The image build did not start on the first push

**What happened:** After the first push to GitHub, the checks ran but the image build did not. Nothing reported an error.

**Why:** The build only starts when certain files change. The first push created the branch, so there was no earlier version to compare with. That is the likely reason, but it was not confirmed.

**Fix:** Push a change to one of those files. The workflow can also be started by hand on GitHub.

**Lesson:** After setting up automation, check that it ran. A job that never starts does not fail either.

## Switching the cluster off was not clean

**What happened:** Podman gave the cluster 30 seconds to stop and then killed it. It also reported `rootless netns: kill network process: permission denied`, although the cluster had stopped.

**Why:** These are two separate problems. The apps inside did not stop in time when the whole node was told to stop at once. And on Ubuntu, a security rule (AppArmor) does not let Podman end its own network helper. The system log shows that refusal at the same second.

**Fix:** `make stop` stops Kubernetes and the apps first, and then the node. It ignores that Podman error and checks whether the node has really stopped.

**Lesson:** An exit code can be wrong about the thing you care about. Check the result itself. And read the system log: it had the answer that the error message left out.
