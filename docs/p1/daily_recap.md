# 🔁 p1 Daily Recap — Every Command, In Order, With Why

Open this before starting each p2 session. It's the whole `p1` story
chronologically — what we built, what broke, what we ran to find out why,
and how it got fixed. Deep-dive explanations live in their own docs
(linked inline); this file is the fast, complete refresh.

**How to use it:** don't just re-read passively — before checking each
"why," try to answer it yourself first. That's the same retrieval-practice
principle the [p2 learning plan](../p2/learning_plan.md) is built on.

---

## 1. The setup — `p1/Vagrantfile`

Two VMs on a private VirtualBox network:

```ruby
config.vm.box = "ubuntu/jammy64"       # was focal64 originally — see §4

config.vm.define "abdeel-oS" do |server|
  server.vm.hostname = "abdeel-oS"
  server.vm.network "private_network", ip: "192.168.56.110"
  # vb.memory = 2048, vb.cpus = 2
end

config.vm.define "abdeel-oSW" do |worker|
  worker.vm.hostname = "abdeel-oSW"
  worker.vm.network "private_network", ip: "192.168.56.111"
  # vb.memory = 1024, vb.cpus = 1
end
```

**Why `private_network` and not NAT or bridged:** it's VirtualBox's
Host-Only Networking — creates a virtual switch that both VMs *and the
host* plug into, giving stable, isolated IPs with no exposure to the real
LAN. Full explanation: [vir_switch.md](../concepts/vir_switch.md).

**Recall check:** what IP does the host itself get on that virtual
switch, and why does that matter?
<details><summary>answer</summary>Commonly <code>192.168.56.1</code> via a virtual adapter like <code>vboxnet0</code> — it's why you can <code>curl</code>/<code>kubectl</code> straight from the host terminal, not just from inside a VM.</details>

---

## 2. Server script — `k3s_server_install.sh`, run in order

```bash
SERVER_IP="192.168.56.110"

curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 \
  --node-ip $SERVER_IP --tls-san $SERVER_IP --advertise-address $SERVER_IP \
  --flannel-iface enp0s8" sh -
```
Installs K3s in **server mode** (default — no `K3S_URL` set). Each flag:
`--write-kubeconfig-mode 644` makes the generated kubeconfig
world-readable; `--node-ip`/`--advertise-address` pin the node's identity
to the private-network IP instead of the NAT adapter; `--tls-san` adds
that IP to the cert's valid names; `--flannel-iface` pins pod networking
to the right NIC. Full breakdown: [k3s_scripts.md §2](../concepts/k3s_scripts.md).

```bash
while ! systemctl is-active --quiet k3s; do sleep 10; done   # (retry-loop shape)
while true; do
  STATUS=$(k3s kubectl get nodes)
  echo "$STATUS" | grep -qw "Ready" && break
  sleep 10
done
```
Wait for the service, then wait for the node to actually be `Ready`.
`grep -qw` (whole word) matters — plain `grep -q "Ready"` would wrongly
match `NotReady` too, since `Ready` is a substring of it.

```bash
sudo chmod 644 /var/lib/rancher/k3s/server/node-token
```
Token starts root-only (`600`); the worker will need to read it remotely
as the `vagrant` user later.

```bash
sudo rm -f /usr/local/bin/kubectl
KUBECTL_VERSION=$(curl -L -s https://dl.k8s.io/release/stable.txt)
curl -LO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
chmod +x kubectl && sudo mv kubectl /usr/local/bin/kubectl
```
K3s's installer drops a `kubectl` that's just a **symlink to the `k3s`
binary itself**, not real kubectl. We remove that and install the real,
standalone binary — the subject explicitly requires installing kubectl
"as well." Full story: [verification_commands.md §1](../commands/verification_commands.md).

```bash
sudo mkdir -p /home/vagrant/.kube
sudo cp /etc/rancher/k3s/k3s.yaml /home/vagrant/.kube/config
sudo chown vagrant:vagrant /home/vagrant/.kube/config
sudo chmod 600 /home/vagrant/.kube/config
```
Copies the admin kubeconfig to where real kubectl looks by default
(`~/.kube/config`) for the `vagrant` user specifically, then locks
permissions back down.

```bash
KUBECONFIG=/etc/rancher/k3s/k3s.yaml kubectl get nodes
```
Final sanity check — explicitly pointed at the kubeconfig rather than
relying on the default lookup, because this whole script runs as **root**
during provisioning, not as `vagrant` (see §5 — this exact line caused a
real failure).

**Recall check:** why does `--write-kubeconfig-mode 644` not make the
`node-token` chmod step unnecessary — aren't they the same kind of fix?
<details><summary>answer</summary>No — they're two completely different files. <code>--write-kubeconfig-mode</code> only affects <code>/etc/rancher/k3s/k3s.yaml</code>; the token lives at a separate path and needed its own explicit <code>chmod</code>.</details>

---

## 3. Agent script — `k3s_agent_install.sh`, run in order

```bash
SERVER_IP="192.168.56.110"
WORKER_IP="192.168.56.111"
SSH_KEY="/vagrant/.vagrant/machines/abdeel-oS/virtualbox/private_key"
sleep 30
```
Coarse head start before hammering the server with SSH attempts.

```bash
while ! ssh -o ConnectTimeout=5 -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -i $SSH_KEY vagrant@$SERVER_IP "exit"
do sleep 10; done
```
`StrictHostKeyChecking=no` + `UserKnownHostsFile=/dev/null` skip the
interactive host-key prompt that would otherwise hang forever with no TTY
to answer it. `-i $SSH_KEY` uses Vagrant's own generated keypair — this is
what "SSH with no password" means in practice.

```bash
NODE_TOKEN=$(ssh ... vagrant@$SERVER_IP "sudo cat /var/lib/rancher/k3s/server/node-token")
```
Fetches the join token over SSH — the only channel between the two
isolated VMs, since there's no shared filesystem.

```bash
curl -sfL https://get.k3s.io | K3S_URL="https://$SERVER_IP:6443" \
  K3S_TOKEN="$NODE_TOKEN" \
  INSTALL_K3S_EXEC="--node-ip $WORKER_IP --flannel-iface enp0s8" sh -
```
Setting `K3S_URL` is the **single deciding factor** that makes this
install **agent mode** instead of server mode — no control plane of its
own, just kubelet + containerd joining the existing cluster.

```bash
while ! systemctl is-active --quiet k3s-agent; do sleep 10; done
```
Note the different service name: `k3s-agent`, not `k3s`.

**Recall check:** what would happen if this script installed K3s without
setting `K3S_URL` at all?
<details><summary>answer</summary>It would install as its own independent single-node <b>server</b>, not join yours — two separate clusters that each look healthy on their own. Proved hands-on in <a href="../hands_on_walkthrough.md">hands_on_walkthrough.md, Variation G</a>.</details>

---

## 4. The crash-loop bug — chronological investigation

Symptom: `k3s` service kept restarting, logs full of `connection reset by
peer` on `127.0.0.1:6443`. Full writeup:
[k3s_server_crashloop.md](../errors_fix/k3s_server_crashloop.md).

Commands run, in order, and what each one ruled in/out:
```bash
df -h /                                    # disk fine
free -h ; dmesg | grep -i "out of memory"  # memory fine
sudo systemctl show k3s -p NRestarts       # confirmed a real, ongoing loop
sudo journalctl -u k3s --no-pager | grep -E "Succeeded|Failed"
```
**The breakthrough line:** `k3s.service: Succeeded` — not `Failed`. The
process was exiting **on purpose** (exit code 0), not crashing. That
completely reframes the question from "what crashed it" to "why did it
choose to shut down."

```bash
sudo journalctl -u k3s --no-pager -o short-iso   # full one-cycle log dump
```
Found the real trigger a few lines before shutdown:
```
Error: failed to validate kubelet configuration ... kubelet is configured
to not run on a host using cgroup v1.
```
Confirmed directly:
```bash
stat -fc %T /sys/fs/cgroup/    # -> tmpfs = cgroup v1 (bad)
cat /etc/os-release             # -> Ubuntu 20.04.6 LTS (focal64)
```

**Fix:** `ubuntu/focal64` defaults to legacy cgroup v1; this K3s version's
kubelet refuses to start on it. Switched the box to `ubuntu/jammy64`
(22.04 — defaults to cgroup v2, and is also the newest **official**
Canonical box; `ubuntu/noble64` doesn't actually exist on Vagrant Cloud,
confirmed via `https://app.vagrantup.com/api/v1/box/ubuntu/noble64` →
404). Verified after rebuild:
```bash
stat -fc %T /sys/fs/cgroup/     # -> cgroup2fs
sudo systemctl show k3s -p NRestarts   # -> 0, stayed 0
```

**Recall check:** why did `Failed to migrate node-password secrets:
context canceled` show up in the logs if the real problem was kubelet,
not that migration step?
<details><summary>answer</summary>It's a downstream symptom, not the cause — when K3s decided to shut down because of the kubelet failure, every in-flight operation (including that migration) had its context canceled as a side effect of the whole process tearing down.</details>

---

## 5. The "runs as root" bug — final provisioning failure

Symptom, after the cgroup fix: `vagrant up` got all the way to `Server
setup done`, then failed with `kubectl get nodes` printing `connection
refused` to `localhost:8080`.

**Cause:** Vagrant's shell provisioner runs the whole script as **root**,
not as `vagrant`. The script had already correctly set up
`/home/vagrant/.kube/config` for later interactive use — but its own
*final* line, a bare `kubectl get nodes`, ran as root and looked for
`/root/.kube/config`, which never existed. With no kubeconfig found
anywhere, kubectl fell back to its legacy last-resort default
(`localhost:8080`), got refused, and `set -e` killed the whole script.

**Fix:**
```bash
KUBECONFIG=/etc/rancher/k3s/k3s.yaml kubectl get nodes
```
Explicitly pointing at the real kubeconfig sidesteps the whole
which-user's-home-directory question.

---

## 6. Verification commands cheat sheet

Full explanations: [verification_commands.md](../commands/verification_commands.md).

```bash
readlink -f $(which kubectl)                      # real binary, or still the k3s alias?
sudo systemctl show k3s -p NRestarts               # 0 = healthy, climbing = looping
sudo journalctl -u k3s --no-pager | grep -E "Succeeded|Failed"   # exited on purpose, or crashed?
stat -fc %T /sys/fs/cgroup/                        # cgroup2fs = good, tmpfs = bad
kubectl get nodes -o wide                          # run more than once — check for flapping
sudo ss -tlnp | grep 6443                          # confirm apiserver is actually bound
```

---

## 7. Git — what's committed and how

```bash
git init
git add .gitignore p1 docs en.subject.pdf
git commit -m "..."
```
`.vagrant/` and `*.log` are gitignored — machine-specific runtime state,
not part of the submission. Full workflow: [git_guide.md](../git_guide.md).

---

## Before moving to p2: quick self-test

Answer these cold, no scrolling up:
1. What's the one flag that determines server vs. agent mode?
2. What's the actual difference between `grep -q` and `grep -qw` here, and which bug does it prevent?
3. What single systemd log word (not an error message) was the key clue in the crash-loop investigation?
4. Why did the *last line* of the server script fail even after everything else succeeded?
5. Why is `.vagrant/` excluded from git?

If any of those took more than a few seconds, skim that section above
again before starting today's p2 work.
