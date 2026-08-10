# 🧪 Hands-On Walkthrough & Test Variations

Two things in one doc:

- **Part 1** — boot the VMs with provisioning skipped and manually type out
  every line of [k3s_server_install.sh](../p1/scripts/k3s_server_install.sh)
  and [k3s_agent_install.sh](../p1/scripts/k3s_agent_install.sh) yourself.
- **Part 2** — a set of *deliberate breakages*: remove one flag or step at a
  time, watch exactly how it fails, then put it back. This is what actually
  builds defendable understanding — anyone can recite what a flag does,
  but if you've watched the cluster break without it and fixed it yourself,
  you can answer *any* "what if you removed X" question without hesitating.

Companion references: [k3s_scripts.md](concepts/k3s_scripts.md) (line-by-line
explanation), [verification_commands.md](commands/verification_commands.md)
(the diagnostic commands used below), and
[k3s_server_crashloop.md](errors_fix/k3s_server_crashloop.md) (a real bug
this exact method uncovered).

---

## Part 1: Manual walkthrough

### 1.0 Clean slate

```bash
cd /home/fury/Desktop/1337/IOT/p1
vagrant status
vagrant destroy -f      # only if VMs already exist from a previous run
vagrant up --no-provision
```
`--no-provision` boots both VMs and wires up the private network
(`.110`/`.111`) but skips running the shell scripts — you'll type
everything yourself. Open **two terminals**, one per VM.

### 1.1 Terminal 1 — server, by hand

```bash
vagrant ssh abdeel-oS
```
```bash
SERVER_IP="192.168.56.110"

export INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 --node-ip $SERVER_IP --tls-san $SERVER_IP --advertise-address $SERVER_IP --flannel-iface enp0s8"
curl -sfL https://get.k3s.io | sh -
```
```bash
sudo systemctl status k3s          # repeat until "active (running)"
k3s kubectl get nodes               # repeat until STATUS shows Ready
```
```bash
sudo chmod 644 /var/lib/rancher/k3s/server/node-token
cat /var/lib/rancher/k3s/server/node-token
```
```bash
sudo rm -f /usr/local/bin/kubectl   # drop the k3s-symlink alias
KUBECTL_VERSION=$(curl -L -s https://dl.k8s.io/release/stable.txt)
curl -LO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
chmod +x kubectl
sudo mv kubectl /usr/local/bin/kubectl
kubectl version --client
```
```bash
sudo mkdir -p /home/vagrant/.kube
sudo cp /etc/rancher/k3s/k3s.yaml /home/vagrant/.kube/config
sudo chown vagrant:vagrant /home/vagrant/.kube/config
sudo chmod 600 /home/vagrant/.kube/config
kubectl get nodes
```
Leave this session open.

### 1.2 Terminal 2 — worker, by hand

```bash
vagrant ssh abdeel-oSW
```
```bash
SERVER_IP="192.168.56.110"
WORKER_IP="192.168.56.111"
SSH_KEY="/vagrant/.vagrant/machines/abdeel-oS/virtualbox/private_key"

ssh -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i $SSH_KEY vagrant@$SERVER_IP "exit"
echo $?
```
```bash
NODE_TOKEN=$(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i $SSH_KEY vagrant@$SERVER_IP "sudo cat /var/lib/rancher/k3s/server/node-token")
echo $NODE_TOKEN
```
```bash
export K3S_URL="https://$SERVER_IP:6443"
export K3S_TOKEN="$NODE_TOKEN"
export INSTALL_K3S_EXEC="--node-ip $WORKER_IP --flannel-iface enp0s8"
curl -sfL https://get.k3s.io | sh -
```
```bash
sudo systemctl status k3s-agent
```

### 1.3 Confirm the join (back in Terminal 1)

```bash
kubectl get nodes -o wide
```
Both `abdeel-oS` and `abdeel-oSW` should show `Ready`.

### 1.4 Reset without rebuilding

```bash
sudo /usr/local/bin/k3s-uninstall.sh          # on the server
sudo /usr/local/bin/k3s-agent-uninstall.sh    # on the worker
```
Use this between variations in Part 2 instead of `vagrant destroy` — much
faster, and it's exactly what real K3s troubleshooting looks like.

---

## Part 2: Test variations — break it on purpose

For each variation: make the change, reinstall (`k3s-uninstall.sh` then
reinstall, per §1.4), observe, understand, then **put the flag back** before
moving to the next one. Do these one at a time — stacking multiple broken
things at once makes the symptom ambiguous.

### Variation A — drop `--node-ip`

```bash
export INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 --tls-san $SERVER_IP --advertise-address $SERVER_IP --flannel-iface enp0s8"
curl -sfL https://get.k3s.io | sh -
kubectl get nodes -o wide
```
**Expect:** the node still registers, but the `INTERNAL-IP` column shows
`10.0.2.15` (the NAT adapter's address) instead of `192.168.56.110`. K3s
auto-picked *an* interface — just not the one you wanted. On a real
multi-node cluster this breaks server↔worker pod traffic, because the
worker would try to reach the server on an IP that's private to the
server's own NAT adapter and unreachable from outside it.

### Variation B — drop `--tls-san`

```bash
export INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 --node-ip $SERVER_IP --advertise-address $SERVER_IP --flannel-iface enp0s8"
curl -sfL https://get.k3s.io | sh -
curl -k https://192.168.56.110:6443/version   # -k ignores cert errors, still works
curl https://192.168.56.110:6443/version      # no -k this time
```
**Expect:** the second `curl` fails with a certificate validation error —
something like *"certificate is valid for 127.0.0.1, ..., not
192.168.56.110"*. The server is reachable, but nothing is willing to trust
it at that address without disabling verification. This is why the worker
joining via `K3S_URL="https://192.168.56.110:6443"` would fail identically
without this flag.

### Variation C — drop `--flannel-iface`

```bash
export INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 --node-ip $SERVER_IP --tls-san $SERVER_IP --advertise-address $SERVER_IP"
curl -sfL https://get.k3s.io | sh -
ip -4 addr show flannel.1
```
**Expect:** the cluster still comes up (single-node, so nothing forces the
issue immediately), but check which IP Flannel's VXLAN interface bound to
— on a VM with two NICs, Flannel may silently pick the NAT adapter instead
of `enp0s8`. This is the subtlest of the four flags to prove wrong on a
single node — the real proof only shows up once the worker joins and
cross-node pod traffic silently fails despite both nodes showing `Ready`.

### Variation D — the `grep -w` word-boundary bug

No need to break the whole cluster for this one — simulate it directly:
```bash
echo "abdeel-oSW   NotReady   <none>" | grep -q "Ready" && echo "MATCHED (wrong!)" || echo "no match"
echo "abdeel-oSW   NotReady   <none>" | grep -qw "Ready" && echo "MATCHED (wrong!)" || echo "no match"
```
**Expect:** the first line prints `MATCHED (wrong!)` — plain `grep -q
"Ready"` treats a `NotReady` node as if it were ready, because `Ready` is a
substring of `NotReady`. The second line correctly prints `no match`. This
is exactly the bug `k3s_server_install.sh` avoids by using `grep -qw`
(see [k3s_scripts.md](concepts/k3s_scripts.md) §2).

### Variation E — skip the node-token `chmod`

```bash
# on the server, reinstall without the chmod step:
sudo /usr/local/bin/k3s-uninstall.sh
export INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 --node-ip $SERVER_IP --tls-san $SERVER_IP --advertise-address $SERVER_IP --flannel-iface enp0s8"
curl -sfL https://get.k3s.io | sh -
ls -la /var/lib/rancher/k3s/server/node-token   # note: 600, root-only
```
```bash
# on the worker, try reading it WITHOUT sudo this time:
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i $SSH_KEY vagrant@$SERVER_IP "cat /var/lib/rancher/k3s/server/node-token"
```
**Expect:** `Permission denied` — the `vagrant` user can't read a
root-owned `600` file. This proves why the server script's
`sudo chmod 644 .../node-token` step exists: without it, the worker's `sudo
cat` in the real script still works (because it uses `sudo` remotely), but
loosening the permission ahead of time is what makes that remote `sudo`
succeed without a password prompt getting in the way on some
configurations — try it both ways and compare.

### Variation F — remove `StrictHostKeyChecking=no`

```bash
ssh -o UserKnownHostsFile=/dev/null -i $SSH_KEY vagrant@$SERVER_IP "exit"
```
**Expect:** an interactive prompt — *"Are you sure you want to continue
connecting (yes/no/[fingerprint])?"* — that hangs forever inside a
non-interactive provisioning script (no TTY to answer it), which is
exactly why `k3s_agent_install.sh`'s retry loop would spin for 200 seconds
and then fail outright if this flag were missing.

### Variation G — omit `K3S_URL` when installing the "worker"

```bash
# on the worker VM — install without K3S_URL/K3S_TOKEN at all:
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--node-ip $WORKER_IP --flannel-iface enp0s8" sh -
sudo systemctl status k3s        # note: "k3s", not "k3s-agent"
k3s kubectl get nodes
```
**Expect:** the worker installs and starts its **own independent
single-node cluster** instead of joining yours — a completely separate
`k3s` service (not `k3s-agent`) with its own control plane. This is the
cleanest possible demonstration that `K3S_URL` is the single deciding
factor between server mode and agent mode (see
[k3s_scripts.md](concepts/k3s_scripts.md) §5, Q2). Clean it up with
`sudo /usr/local/bin/k3s-uninstall.sh` afterward — the uninstaller is the
same regardless of which mode it was running in.

### Variation H — cgroup v1 vs v2 (already hit for real)

This one isn't hypothetical — it's the actual bug documented in
[k3s_server_crashloop.md](errors_fix/k3s_server_crashloop.md). If you
want to reproduce it on purpose to see the failure mode again:
```bash
stat -fc %T /sys/fs/cgroup/    # cgroup2fs on jammy64 — this is why it now works
```
There's no need to actually revert the box to `focal64` to "prove" this one
— the crash-loop doc already has the full live investigation, including
the exact log line (`kubelet is configured to not run on a host using
cgroup v1`) that gives it away.

### Variation I — kubectl as a k3s-symlink vs. a real binary

```bash
readlink -f $(which kubectl)
```
Right after a fresh `curl -sfL https://get.k3s.io | sh -` and before
running the kubectl-install block from §1.1, this prints
`/usr/local/bin/k3s` — proving `kubectl` is currently just an alias. Run it
again after the kubectl-install block, and it should resolve to a real
binary with no further symlink. See
[verification_commands.md §1](commands/verification_commands.md) for the
full explanation of why this distinction matters for the subject's
requirement to "install kubectl... as well."

---

## Quick reference: revert command for every variation

```bash
sudo /usr/local/bin/k3s-uninstall.sh
sudo /usr/local/bin/k3s-agent-uninstall.sh   # worker only
```
Then re-run the correct, full command from Part 1 to get back to a known-good
state before starting the next variation.
