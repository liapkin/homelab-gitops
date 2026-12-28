#!/usr/bin/env python3
"""A local page that shows what the cluster is doing. Start it with "make play".

It only listens on this computer and can only run the experiments listed below.
"""
import json
import pathlib
import subprocess
import threading
import time
import urllib.request
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = 8090
HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
KUBECTL = ["kubectl", "--context", "kind-homelab"]
APP = "app.kubernetes.io/name=budget-tracker"

# "cmd" is what the button runs and what the page shows. An experiment without
# "run" is for the terminal only, because it needs a commit.
EXPERIMENTS = [
    {"id": "kill", "title": "Kill the app",
     "watch": "The pod disappears and Kubernetes starts a new one. The record count stays the same, because the data is on a volume and not in the pod.",
     "run": KUBECTL + ["-n", "budget-dev", "delete", "pod", "-l", APP, "--wait=false"]},
    {"id": "scale", "title": "Switch it off behind Git's back",
     "watch": "Git says one copy should run. Argo CD notices the difference and starts the app again.",
     "run": KUBECTL + ["-n", "budget-dev", "scale", "deployment/budget", "--replicas=0"]},
    {"id": "service", "title": "Cut the network path",
     "watch": "The pod keeps running, but dev stops answering. Argo CD puts the service back.",
     "run": KUBECTL + ["-n", "budget-dev", "delete", "service", "budget"]},
    {"id": "write", "title": "Try to change the app's files",
     "watch": "This is supposed to fail: the file system is read-only, so an attacker cannot change the code.",
     "run": KUBECTL + ["-n", "budget-dev", "exec", "deployment/budget", "-c", "api", "--", "touch", "/app/server/hello"]},
    {"id": "backup", "title": "1. Make a backup",
     "watch": "A job starts, copies the database, checks the copy and stops.",
     "run": ["make", "--no-print-directory", "backup"]},
    {"id": "wipe", "title": "2. Delete all the data", "needs": "backup",
     "watch": "The app restarts and the record count is 0, yet everything is green. Being up and being right are different things.",
     "run": ["make", "--no-print-directory", "wipe"]},
    {"id": "restore", "title": "3. Get the data back", "needs": "backup",
     "watch": "A job puts the backup in place, the app restarts, and the count comes back.",
     "run": ["make", "--no-print-directory", "restore"]},
    {"id": "bad", "title": "Deploy a version that does not exist",
     "watch": "The new pod cannot start and dev goes down. Prod is not affected. Then undo it with the second command.",
     "cmd": "sed -i 's/tag: [^ ]*/tag: does-not-exist/' gitops/envs/dev.yaml && git commit -am 'Bad deploy' && git push\n"
            "git revert --no-edit HEAD && git push"},
]

NODE = "homelab-control-plane"
POWER = {
    "stop": {"id": "stop", "run": ["make", "--no-print-directory", "stop"], "steps": [
        ["Stop Kubernetes from restarting things", f"podman exec {NODE} systemctl stop kubelet"],
        ["Stop the apps", f"podman exec {NODE} sh -c 'crictl ps -q | xargs -r crictl stop -t 10'"],
        ["Stop the cluster itself. On Ubuntu this prints a 'permission denied' error about the network, which is harmless", f"podman stop -t 45 {NODE}"],
        ["Check: it should say Exited", f"podman ps -a --filter name={NODE}"],
        ["Stop this page, in the terminal where it runs", "Ctrl+C"]]},
    "start": {"id": "start", "run": ["make", "--no-print-directory", "start"], "steps": [
        ["Go to the project", "cd ~/Projects/homelab-gitops"],
        ["Start the cluster. The first part lets it limit memory and CPU without root", f"systemd-run --scope --user -q -p Delegate=yes podman start {NODE}"],
        ["Check that Kubernetes is up", "kubectl --context kind-homelab get nodes"],
        ["Wait until all four are Synced and Healthy", "kubectl --context kind-homelab -n argocd get applications --watch"],
        ["Start this page", "make play"]]},
}

lock = threading.Lock()
feed = deque(maxlen=200)
state = {"up": False, "envs": {}, "apps": [], "monitoring": []}
running = None
backup_seen = False
seq = 0


def say(kind, text):
    global seq
    with lock:
        seq += 1
        feed.append({"n": seq, "t": time.strftime("%H:%M:%S"), "kind": kind, "text": text})


def shown(e):
    if "cmd" in e:
        return e["cmd"]
    return " ".join(f"'{a}'" if any(c in a for c in ' ;"()') else a for a in e["run"] if a != "--no-print-directory")


def kube(*args):
    out = subprocess.run(KUBECTL + list(args) + ["-o", "json", "--request-timeout=5s"],
                         capture_output=True, text=True, timeout=15)
    if out.returncode:
        raise RuntimeError(out.stderr.strip()[-300:])
    return json.loads(out.stdout)["items"]


def get(url):
    with urllib.request.urlopen(url, timeout=2) as r:
        return json.load(r)


def alerts():
    """Our own alerts, as Prometheus sees them. None if it does not answer."""
    out = subprocess.run(KUBECTL + ["get", "--request-timeout=3s", "--raw", "/api/v1/namespaces/monitoring/services/"
                                    "monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/rules?type=alert"],
                         capture_output=True, text=True, timeout=10)
    if out.returncode:
        return None
    return [{"name": r["name"], "state": r["state"], "text": [a["annotations"]["summary"] for a in r["alerts"]]}
            for g in json.loads(out.stdout)["data"]["groups"] for r in g["rules"] if r["name"].startswith("Budget")]


def pod_view(p):
    st = p.get("status", {})
    status = st.get("phase", "Unknown")
    containers = []
    for c in st.get("initContainerStatuses", []) + st.get("containerStatuses", []):
        waiting = c.get("state", {}).get("waiting", {}).get("reason")
        if waiting and waiting not in ("PodInitializing", "ContainerCreating"):
            status = waiting
    for c in st.get("containerStatuses", []):
        containers.append({"name": c["name"], "ready": c["ready"], "restarts": c["restartCount"]})
    if p["metadata"].get("deletionTimestamp"):
        status = "Stopping"
    elif status == "Running" and not all(c["ready"] for c in containers):
        status = "Starting"
    elif status == "Pending":
        status = "Starting"
    job = p["metadata"].get("labels", {}).get("job-name")
    main = p["spec"]["containers"][0]
    return {"name": p["metadata"]["name"], "ns": p["metadata"]["namespace"], "status": status,
            "containers": containers, "job": job, "image": main["image"].rsplit(":", 1)[-1],
            "created": p["metadata"]["creationTimestamp"]}


def commit_title(rev):
    out = subprocess.run(["git", "-C", str(ROOT), "log", "-1", "--format=%s", rev, "--"],
                         capture_output=True, text=True)
    return out.stdout.strip()


def look(old):
    pods = [pod_view(p) for p in kube("get", "pods", "-A")]
    apps = []
    for a in kube("get", "applications", "-n", "argocd"):
        s = a.get("status", {})
        rev = s.get("sync", {}).get("revision") or next(iter(s.get("sync", {}).get("revisions", [])[-1:]), "")
        apps.append({"name": a["metadata"]["name"], "sync": s.get("sync", {}).get("status", "Unknown"),
                     "health": s.get("health", {}).get("status", "Unknown"),
                     "rev": rev[:7], "commit": commit_title(rev) if len(rev) == 40 else ""})
    envs = {}
    for env, port in (("dev", 8081), ("prod", 8082)):
        try:
            records = len(get(f"http://localhost:{port}/api/records"))
            answers = True
        except Exception:
            records, answers = None, False
        envs[env] = {"port": port, "answers": answers, "records": records,
                     "pods": [p for p in pods if p["ns"] == f"budget-{env}"]}
    return {"up": True, "envs": envs, "apps": apps, "alerts": alerts(),
            "monitoring": [p for p in pods if p["ns"] == "monitoring" and not p["job"]]}


def compare(old, new):
    """Turn the difference between two looks into sentences for the feed."""
    for env, now in new["envs"].items():
        was = old["envs"].get(env)
        if not was:
            continue
        before = {p["name"]: p for p in was["pods"]}
        after = {p["name"]: p for p in now["pods"]}
        for name, p in after.items():
            what = "job" if p["job"] else "pod"
            if name not in before:
                say("k8s", f"{env}: new {what} {name}")
            if name not in before or before[name]["status"] != p["status"]:
                bad = p["status"] not in ("Running", "Starting", "Stopping", "Succeeded")
                say("bad" if bad else "k8s", f"{env}: {name} is {p['status']}")
        for name in before.keys() - after.keys():
            say("k8s", f"{env}: {name} is gone")
        if was["answers"] != now["answers"]:
            say("good" if now["answers"] else "bad", f"{env}: the app {'answers again' if now['answers'] else 'does not answer'}")
        a, b = was.get("last_records"), now["records"]
        now["last_records"] = a if b is None else b
        if a is not None and b is not None and a != b:
            say("good" if b > a else "bad", f"{env}: records went from {a} to {b}")
    before = {a["name"]: a["state"] for a in old.get("alerts") or []}
    for a in new["alerts"] or []:
        if a["name"] in before and before[a["name"]] != a["state"]:
            kind = {"firing": "bad", "inactive": "good"}.get(a["state"], "k8s")
            say(kind, f"Alert {a['name']} is {a['state']}")
    before = {a["name"]: a for a in old["apps"]}
    for a in new["apps"]:
        w = before.get(a["name"])
        if not w:
            continue
        if w["rev"] != a["rev"] and a["rev"]:
            say("argo", f"Argo CD: {a['name']} moved to commit {a['rev']} {a['commit']}")
        if (w["sync"], w["health"]) != (a["sync"], a["health"]):
            good = (a["sync"], a["health"]) == ("Synced", "Healthy")
            say("good" if good else "argo", f"Argo CD: {a['name']} is {a['sync']}, {a['health']}")


def watcher():
    global state
    while True:
        try:
            new = look(state)
            if state["up"]:
                compare(state, new)
            else:
                say("good", "Connected to the cluster")
            for e in new["envs"].values():
                e.setdefault("last_records", e["records"])
        except Exception as err:
            new = {"up": False, "envs": {}, "apps": [], "monitoring": [], "error": str(err)}
            if state["up"]:
                say("bad", "Lost the connection to the cluster")
        state = new
        time.sleep(1.5)


def run(e):
    global running, backup_seen
    try:
        say("you", "$ " + shown(e))
        p = subprocess.Popen(e["run"], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        for line in p.stdout:
            if line.strip():
                say("out", line.rstrip()[:300])
        ok = p.wait() == 0
        if e["id"] == "backup" and ok:
            backup_seen = True
        if e["id"] == "write":
            say("bad" if ok else "good", "The write went through, which should not happen" if ok else "Refused, as it should be")
        elif not ok:
            say("bad", "The command failed")
    except Exception as err:
        say("bad", f"Could not run it: {err}")
    finally:
        running = None


class Handler(BaseHTTPRequestHandler):
    def reply(self, code, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind + "; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def local(self):
        # Other websites must not be able to press the buttons.
        hosts = (f"localhost:{PORT}", f"127.0.0.1:{PORT}")
        origin = self.headers.get("Origin")
        return self.headers.get("Host") in hosts and (origin is None or origin in [f"http://{h}" for h in hosts])

    def do_GET(self):
        if not self.local():
            return self.reply(403, {"error": "localhost only"})
        if self.path == "/":
            return self.reply(200, (HERE / "index.html").read_bytes(), "text/html")
        if self.path == "/api/state":
            with lock:
                lines = list(feed)
            return self.reply(200, {**state, "feed": lines, "running": running, "backup": backup_seen})
        if self.path == "/api/static":
            return self.reply(200, {
                "experiments": [{"id": e["id"], "title": e["title"], "watch": e["watch"], "cmd": shown(e),
                                 "button": "run" in e, "needs": e.get("needs")} for e in EXPERIMENTS],
                "power": {k: v["steps"] for k, v in POWER.items()},
                "lessons": (ROOT / "docs/lessons.md").read_text()})
        self.reply(404, {"error": "not found"})

    def do_POST(self):
        global running
        if not self.local() or self.headers.get("X-Playground") != "1":
            return self.reply(403, {"error": "localhost only"})
        e = next((e for e in [*EXPERIMENTS, *POWER.values()] if self.path == "/api/run/" + e["id"] and "run" in e), None)
        if not e:
            return self.reply(404, {"error": "no such experiment"})
        if e.get("needs") == "backup" and not backup_seen:
            return self.reply(409, {"error": "Make a backup first"})
        with lock:
            if running:
                return self.reply(409, {"error": "Another experiment is still running"})
            running = e["id"]
        threading.Thread(target=run, args=(e,), daemon=True).start()
        self.reply(202, {"ok": True})

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    threading.Thread(target=watcher, daemon=True).start()
    print(f"Playground: http://localhost:{PORT}  (Ctrl+C to stop)", flush=True)
    try:
        ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
    except KeyboardInterrupt:
        pass
