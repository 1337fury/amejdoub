# 🩹 K3s Server Crash-Loop: `connection reset by peer` on 127.0.0.1:6443

## 1. Symptom

The `k3s` systemd service starts, gets partway through initialization
(writes static pod manifests, starts the dynamic listener, controller
manager, certs look fine) — then the `k3s-server` process exits. systemd
restarts it automatically, it gets partway again, exits again, forever.

The three log lines observed:

```
dial tcp 127.0.0.1:6443: connect: connection reset by peer
failed to list *v1.Addon: the server could not find the requested resource (get addons.meta.k8s.io)
Failed to migrate node-password secrets: context canceled
```

## 2. Reading the logs correctly — these are symptoms, not the cause

All three lines are downstream fallout of the same event: **the k3s-server
process shuts itself down**, and everything mid-flight against the local
apiserver at that instant gets reset/canceled as a result. That means the
real question is *why does k3s-server shut itself down*, not what's wrong
with Addons or node-password migration individually.

## 3. Live investigation — connecting to the actual VM

Rather than guess further, I connected directly to `abdeel-oS`
(`vagrant ssh abdeel-oS`) and pulled real diagnostics.

**First, ruled out the obvious suspects:**
```
df -h /        → 37G free (6% used)      — not a disk-space problem
free -h        → 1.9Gi total, no OOM     — not a memory problem
dmesg | grep -i "out of memory"          — nothing, no OOM kills
NRestarts=23   (and climbing)            — confirmed a real, ongoing loop
```

**Then checked *how* the service was ending**, and this is the detail that
broke the case open:
```
Aug 10 15:02:20 abdeel-oS systemd[1]: k3s.service: Succeeded.
```
`Succeeded` — **not** `Failed`, **not** `killed`, **not** an OOM signal.
The process is exiting **on purpose, with status 0**, every single cycle.
That ruled out crashes, panics, and resource starvation entirely and
pointed at something inside k3s deciding to shut itself down cleanly.

**Pulling the full log of one complete start→stop cycle found the actual
trigger, a few lines before the "connection reset" noise starts:**
```
Error: failed to validate kubelet configuration, error: kubelet is
configured to not run on a host using cgroup v1. cgroup v1 support is
unsupported and will be removed in a future release, path: &TypeMeta{...}

level=error msg="Shutdown request received: \"kubelet exited: failed to
validate kubelet configuration, error: kubelet is configured to not run
on a host using cgroup v1...\""
```

**Confirmed directly on the VM:**
```bash
$ stat -fc %T /sys/fs/cgroup/
tmpfs                          # cgroup v1 (legacy). cgroup v2 shows "cgroup2fs".

$ cat /etc/os-release
PRETTY_NAME="Ubuntu 20.04.6 LTS"
VERSION_ID="20.04"
```

## 4. Root cause (confirmed, not guessed)

The `Vagrantfile` was using `ubuntu/focal64` (**Ubuntu 20.04**), which still
boots with the **legacy cgroup v1 hierarchy** by default. The K3s version
being installed (`v1.36.3+k3s1`) ships a kubelet that **refuses to start on
cgroup v1** and validates this at boot.

Full causal chain, now fully explained end to end:

1. `k3s server` starts. The apiserver, etcd (kine), scheduler, and
   controller-manager all come up fine — none of them care about cgroups.
2. Kubelet starts as part of the same process and immediately fails its own
   config validation because the host is on cgroup v1.
3. K3s's internal supervisor treats a failed kubelet as fatal to the whole
   node and issues a **graceful shutdown** of everything it just started.
4. That shutdown is what produces the three original log lines: anything
   still talking to `127.0.0.1:6443` gets `connection reset`, the Addon CRD
   watch gets cut off mid-establishment, and the node-password migration's
   context gets canceled — all in the ~2-3 seconds between "up and running"
   and "Closing database connections...".
5. Because the shutdown is clean (exit code 0), systemd logs `Succeeded`
   and, per `Restart=always` / `RestartSec=5s` in the unit file, tries
   again 5 seconds later — and fails identically, forever.

This also means the `errors_fix` folder's original hypothesis in an earlier
draft of this doc (stale datastore state from repeated manual
install/uninstall cycles) was **not** the actual cause here — it was a
reasonable guess from the log text alone, but live inspection of the VM
disproved it (no panic, no datastore error anywhere in the logs; a clean,
deliberate shutdown every time, always at the exact same kubelet
validation step).

## 5. The fix

`ubuntu/focal64` (20.04) is also no longer "the latest stable version" the
subject requires ([en.subject.pdf](../../en.subject.pdf), Part 1) — so fixing
this bug and fixing subject compliance are the same change. Move to a box
that defaults to cgroup v2.

**[p1/Vagrantfile](../../p1/Vagrantfile) already updated:**
```ruby
config.vm.box = "ubuntu/jammy64"   # Ubuntu 22.04 LTS — cgroup v2 by default
```

Note: an earlier version of this fix pointed at `ubuntu/noble64` (Ubuntu
24.04). That box **does not exist** — Canonical's official `ubuntu/` org on
Vagrant Cloud stops at `jammy64` (confirmed via
`https://app.vagrantup.com/api/v1/box/ubuntu/noble64` → `"box not found"`),
which is what produced the `404`/"could not be found in the remote
catalog" error. `jammy64` is still officially maintained (last updated Oct
2024) and, like every Ubuntu release since 21.10, defaults to the cgroup v2
unified hierarchy — which is the only property that actually matters here.
If literal "24.04" matters more than "official Canonical box" for your
defense, `bento/ubuntu-24.04` is a reputable, actively-maintained
third-party alternative that also defaults to cgroup v2 — but `jammy64` is
the safer choice to defend since it's straight from Canonical.

To apply it, rebuild both VMs from scratch (the box itself, not just the
provisioning, needs to change):
```bash
cd /home/fury/Desktop/1337/IOT/p1
vagrant destroy -f
vagrant up
```

**Verify the fix worked**, on the server VM:
```bash
stat -fc %T /sys/fs/cgroup/     # should now print "cgroup2fs"
sudo systemctl status k3s       # should settle on "active (running)", 0 restarts
k3s kubectl get nodes           # should show Ready and stay Ready
```

## 6. If you can't change the box (workaround, not recommended)

If there's ever a reason to stay on a cgroup-v1 box, Ubuntu 20.04/21.x can
be switched to cgroup v2 without changing the box, by adding a kernel boot
parameter and rebooting:
```bash
sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="/GRUB_CMDLINE_LINUX_DEFAULT="systemd.unified_cgroup_hierarchy=1 /' /etc/default/grub
sudo update-grub
sudo reboot
```
This is a real fix if applied, but it fights the box's defaults on every
rebuild — moving to a box that's cgroup v2 by default (and satisfies "latest
stable version" from the subject at the same time) is the better call here.

## 7. Takeaway

When a service exits and restarts in a loop, **check whether systemd logs
`Succeeded` or `Failed` before reading a single log line of application
output.** `Succeeded` means the process chose to exit — the bug is "why did
it decide to shut down," not "what crashed it." That one log line is what
turned this from log-reading guesswork into a confirmed root cause.
