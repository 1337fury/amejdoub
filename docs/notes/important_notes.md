# 📌 Important Notes — Quick Defense Reference

Short, high-signal facts that don't fit neatly into one doc but are exactly
the kind of thing an evaluator asks about, or that overturned an assumption
during this project. Each one links to the full deep-dive if you want the
whole story — this file is meant to be skimmed the night before a defense.

---

### K3s's server node is schedulable by default

Unlike vanilla Kubernetes (`kubeadm`), where control-plane nodes are
**tainted** so regular pods refuse to schedule there, **K3s does not taint
its server node**. It can run ordinary workloads right alongside being the
control plane.

**Why it matters:** technically a single K3s VM (server only, no worker)
is already a working, schedulable "cluster." The two-VM setup in `p1` isn't
required by K3s itself — it's the subject deliberately forcing you through
the server↔worker join workflow (token generation, SSH retrieval, agent
registration), because *that mechanism* is the actual skill being tested,
not "get pods running."
→ full explanation: this was covered inline in conversation, not yet its
own doc.

---

### `K3S_URL` is the *only* thing that decides server vs. agent mode

Same `k3s` binary, same installer script either way. Set `K3S_URL` at
install time → installs as an **agent**, joins an existing cluster, no
control plane of its own. Leave it unset → installs as a **server**,
starts a brand-new control plane from scratch.

**Why it matters:** if you install a "worker" without `K3S_URL` (e.g. a
copy-paste mistake), it silently stands up its *own independent
single-node cluster* instead of joining yours — both nodes will look
healthy individually, but you won't have one cluster, you'll have two.
→ proved hands-on in [hands_on_walkthrough.md, Variation G](../hands_on_walkthrough.md).

---

### Official Canonical Ubuntu Vagrant boxes stop at `jammy64` (22.04)

There is no official `ubuntu/noble64` (24.04) box published under the
`ubuntu/` org on Vagrant Cloud — confirmed directly via
`https://app.vagrantup.com/api/v1/box/ubuntu/noble64` → `"box not found"`.
`ubuntu/jammy64` is the newest **official** one, still actively maintained.

**Why it matters:** don't assume a box name exists just because it follows
the naming pattern of older ones — always verify (`vagrant up` will 404 if
wrong, or check the Vagrant Cloud API directly) before committing a box
name to a `Vagrantfile` you'll be evaluated on.
→ full story: [k3s_server_crashloop.md §5](../errors_fix/k3s_server_crashloop.md).

---

### The host machine is also a member of the private-network virtual switch

`private_network` in Vagrant (VirtualBox Host-Only Networking) doesn't
just connect the VMs to each other — VirtualBox also creates a virtual
adapter on the **host** (commonly `vboxnet0`, defaulting to `192.168.56.1`)
and plugs it into the same virtual switch. This is separate from the
host's real Wi-Fi/Ethernet IP.

**Why it matters:** it's *why* `kubectl`/`curl` commands run directly from
the host terminal (not inside a VM) can reach `192.168.56.110` at all.
→ full explanation: [vir_switch.md §4](../concepts/vir_switch.md).

---

### `grep -q "Ready"` has a substring bug; `grep -qw "Ready"` doesn't

`NotReady` *contains* the substring `Ready`, so a naive `grep -q "Ready"`
check treats a not-ready node as ready. `-w` (whole word) requires word
boundaries on both sides, which `NotReady` doesn't have around `Ready`
(the preceding `t` is a word character).

**Why it matters:** this is the exact bug the server install script avoids
— proven in two lines with no cluster needed.
→ reproduce it: [hands_on_walkthrough.md, Variation D](../hands_on_walkthrough.md).

---

### `kubectl` on a fresh K3s install is a symlink to `k3s`, not a real binary

K3s is a multi-call binary (like `busybox`) — `/usr/local/bin/kubectl`
points *at* the `k3s` executable, which detects it was invoked as
`kubectl` and runs its embedded client instead. It behaves almost
identically to real kubectl, with one concrete difference: its default
kubeconfig lookup path is `/etc/rancher/k3s/k3s.yaml`, not `~/.kube/config`.

**Why it matters:** the subject explicitly requires installing kubectl
"as well" — the symlink alone doesn't satisfy that, and it's checkable in
one command.
→ full explanation + check: [verification_commands.md §1](../commands/verification_commands.md).

---

### Kubelet on this K3s version refuses to start under cgroup v1

Confirmed live: `stat -fc %T /sys/fs/cgroup/` returning `tmpfs` (cgroup v1)
on `ubuntu/focal64` (20.04) caused kubelet to fail its own config
validation on every boot, which K3s treats as fatal and responds to with a
**clean, intentional shutdown** (exit code 0) — not a crash. systemd then
restarts it every 5 seconds, forever.

**Why it matters:** systemd logging `Succeeded` instead of `Failed` was
the single log line that turned this from "mysterious crash loop" into a
confirmed root cause — always check that before reading application logs.
→ full investigation: [k3s_server_crashloop.md](../errors_fix/k3s_server_crashloop.md).
