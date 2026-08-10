# ✅ Verification & Diagnostic Commands (Cluster Sanity Checks)

A reference of the exact commands used to investigate and verify the
[k3s crash-loop fix](../errors_fix/k3s_server_crashloop.md) and the
kubectl symlink-vs-standalone issue. Run these any time you want to prove —
to yourself or to an evaluator — that a piece of the setup is genuinely
working, not just "looks fine."

---

## 1. Is `kubectl` the real binary, or just K3s's alias?

```bash
readlink -f $(which kubectl)
```
- **Bad (still the alias):** prints `/usr/local/bin/k3s` — you're running
  K3s's multi-call binary pretending to be kubectl, not a real install.
- **Good (real binary):** prints back a real path with no further symlink
  to resolve, e.g. `/usr/local/bin/kubectl` pointing at an actual ELF file.

```bash
kubectl version --client
```
Prints the client version info. Useful alongside the check above — if this
succeeds but the `readlink` still shows `k3s`, you're looking at K3s's
*embedded* kubectl version, not an independently-installed one.

```bash
echo $KUBECONFIG
```
Shows whether a `KUBECONFIG` environment variable is overriding the
default lookup path. Should normally be empty on these VMs — if it's set,
`kubectl`/`k3s kubectl` will read *that* file instead of `~/.kube/config`,
which can mask a missing/broken kubeconfig copy step.

---

## 2. Is the kubeconfig actually set up for the `vagrant` user?

```bash
ls -la /home/vagrant/.kube/config
```
Confirms the file exists at the path real kubectl defaults to
(`~/.kube/config`). Missing here means either the provisioning script
hasn't run yet, or it died partway (see
[k3s_scripts.md](../concepts/k3s_scripts.md) §2 for what should create it).

```bash
stat -c '%a %U:%G %n' /etc/rancher/k3s/k3s.yaml
```
Shows the permission mode and owner of the *source* admin kubeconfig K3s
generates. Expect `644 root:root` right after install (because of
`--write-kubeconfig-mode 644` in the server script) — and expect
`/home/vagrant/.kube/config` to be `600 vagrant:vagrant` afterward, since
the script tightens permissions once it's copied.

---

## 3. Is the K3s service actually healthy, or silently loop-restarting?

```bash
sudo systemctl status k3s
```
Look at two things specifically, not just the color of the output:
- The **Active:** line — must eventually read `active (running)`, not
  `activating (start)` stuck in place.
- The restart count implied by `systemctl status` output history, or more
  precisely:

```bash
sudo systemctl show k3s -p NRestarts
```
Prints a plain number. `NRestarts=0` (or a small number that stops
growing) is healthy. A number that keeps climbing every time you re-run
this is a live crash-loop — see
[k3s_server_crashloop.md](../errors_fix/k3s_server_crashloop.md).

```bash
sudo journalctl -u k3s --no-pager | grep -E "k3s.service: Succeeded|k3s.service: Failed"
```
The single most useful triage line in the whole investigation. If the
service is looping:
- `Succeeded` repeating means the process is **exiting on purpose** (exit
  code 0) — look for what it decided to shut down for (a fatal
  configuration/validation error), not for a crash.
- `Failed` means it actually crashed/was killed — a different class of
  bug (segfault, OOM-kill, etc.).

```bash
systemctl is-active --quiet k3s && echo "running" || echo "not running"
```
The scriptable, silent version of the same check — this is the exact
condition the retry loop in
[k3s_server_install.sh](../../p1/scripts/k3s_server_install.sh) polls on.

---

## 4. Ruling out resource starvation (disk / memory)

```bash
df -h /
```
Free disk space on root. K3s pulls several container images on first boot
(CoreDNS, Traefik, metrics-server, local-path-provisioner) — a full disk
during that pull can produce crash-loop symptoms that look identical to a
config bug.

```bash
free -h
```
Total/used/free RAM and swap. Ubuntu focal/jammy Vagrant boxes run with no
swap by default, so a memory squeeze here is a real OOM risk, not just
slowness.

```bash
dmesg | grep -i "out of memory"
```
Checks the kernel log for actual OOM-killer activity. Empty output rules
out memory pressure as the cause of a restart entirely.

---

## 5. Cgroup version (the actual root cause of the crash-loop bug)

```bash
stat -fc %T /sys/fs/cgroup/
```
- `tmpfs` → cgroup **v1** (legacy hierarchy).
- `cgroup2fs` → cgroup **v2** (unified hierarchy) — required by recent
  kubelet versions.

```bash
cat /etc/os-release
```
Confirms exactly which Ubuntu release is running. `ubuntu/focal64`
(20.04) defaults to cgroup v1; `ubuntu/jammy64` (22.04, what
[p1/Vagrantfile](../../p1/Vagrantfile) now uses) defaults to cgroup v2.

---

## 6. Finding the real error in a wall of log noise

```bash
sudo journalctl -u k3s --no-pager | grep -n -i -E "panic|fatal|level=fatal|Shutdown request received"
```
When a service is restart-looping, don't read log output top to bottom —
grep for the handful of lines that actually explain a decision (`panic`,
`fatal`, or K3s's own `"Shutdown request received"` message), then read a
few lines of context around *those*, not the hundreds of routine `info`
lines around them.

```bash
sudo journalctl -u k3s --no-pager -o short-iso
```
Same log, but with full ISO timestamps instead of the default relative
format — useful when you need to line up exact event ordering across
multiple log greps (e.g. confirming the gap between "Kube API server is
now running" and "Closing database connections..." during the crash-loop
investigation was only ~2-3 seconds).

---

## 7. Confirming the node actually joined and stayed healthy

```bash
kubectl get nodes -o wide
```
or, before a standalone `kubectl` is installed:
```bash
k3s kubectl get nodes -o wide
```
Run this **more than once, a few seconds apart** — a node flapping between
`Ready` and `NotReady` across repeated calls is a red flag that something
(often the same crash-loop class of bug) is still unstable, even if a
single snapshot looked fine.

```bash
sudo ss -tlnp | grep 6443
```
Confirms something is actually listening on the K3s API server port. Also
useful *before* reinstalling K3s from scratch — if this still shows an old
process bound to `6443` after an uninstall, that's why a fresh install
might fail to bind.
