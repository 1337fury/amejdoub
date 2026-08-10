# 🛠️ Mastering `k3s_server_install.sh` and `k3s_agent_install.sh`

Goal: after this doc you should be able to point at **any single line** in
[p1/scripts/k3s_server_install.sh](../../p1/scripts/k3s_server_install.sh) or
[p1/scripts/k3s_agent_install.sh](../../p1/scripts/k3s_agent_install.sh) and
explain, out loud, *what it does* and *why it's needed*. That's what a
defense actually tests — not memorization, understanding.

We'll go in three passes: the bash building blocks first, then a line-by-line
walkthrough of each script, then a bank of likely defense questions.

---

## 1. The bash building blocks used in both scripts

Before the scripts make sense, you need these five ideas cold.

### 1.1 `set -e`

```bash
set -e
```
This tells bash: *"if any command exits with a non-zero (failure) status,
stop the whole script immediately."* Without it, a failed `curl` or a failed
`cp` would be silently ignored and the script would plow ahead with a broken
setup. This is why we don't need to check `if [ $? -ne 0 ]` after every
single command — `set -e` does that job globally.

**Trap to know:** `set -e` does *not* trigger inside the condition of an
`if` or a `while` loop, because bash considers "the condition failed" to be
a normal, expected outcome there — not a script-ending error. That's exactly
why we're allowed to write `while ! systemctl is-active --quiet k3s` without
the script dying on the first failed check.

### 1.2 Variables and `$(...)` command substitution

```bash
SERVER_IP="192.168.56.110"
STATUS=$(k3s kubectl get nodes)
```
- `SERVER_IP="..."` just stores a string for reuse — no spaces around `=` in
  bash, that's a syntax rule.
- `$(...)` runs a command and captures its **output as text** into a
  variable. `STATUS=$(k3s kubectl get nodes)` runs the `get nodes` command
  and stores the printed table as one big string in `STATUS`, so we can
  `grep` through it afterward instead of hitting the cluster again.

### 1.3 `while` loops with a manual counter (our retry pattern)

Both scripts repeat this shape:

```bash
COUNT=0
while ! <some condition>
do
    COUNT=$((COUNT+1))
    if [ $COUNT -ge 20 ]
    then
        echo "Error: ..."
        exit 1
    fi
    echo "waiting... attempt $COUNT/20"
    sleep 10
done
```
Read it as: *"keep checking every 10 seconds; if it still hasn't worked
after 20 tries (≈200 seconds), give up and exit with an error."* This exists
because provisioning is not instant — `systemctl is-active` right after
`curl | sh` will likely say "not active yet" for a few seconds while the
service boots. Without retries, the script would fail even though the
installer is working correctly, just slightly slower than the next line
expects.

`$((COUNT+1))` is bash **arithmetic expansion** — the `$(( ))` (double
parens) tells bash to do math instead of treating `COUNT+1` as text.

### 1.4 The `curl | sh` install pattern

```bash
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="..." sh -
```
Read this in two halves:
- `curl -sfL https://get.k3s.io` downloads the official K3s install script
  and prints it to stdout. `-s` = silent (no progress bar), `-f` = fail
  loudly on HTTP errors instead of printing an error page, `-L` = follow
  redirects.
- `| sh -` **pipes** that downloaded script straight into a shell to execute
  it immediately, without saving it to a file first. The trailing `-` means
  "read the script from stdin."
- `INSTALL_K3S_EXEC="..."` sitting in front of `sh -` sets an **environment
  variable** just for that one command. The K3s install script reads this
  variable internally and appends everything inside the quotes as extra
  command-line flags to the real `k3s server` (or `k3s agent`) process it
  installs as a systemd service.

### 1.5 `systemctl is-active --quiet <service>`

Asks systemd "is this service currently running?" and answers only through
its **exit code** (0 = yes / running, non-zero = no) — `--quiet` suppresses
any printed text, which is exactly what we want inside a `while ! ...`
condition where we only care about true/false.

---

## 2. Walkthrough: `k3s_server_install.sh`

```bash
SERVER_IP="192.168.56.110"

curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 \
    --node-ip $SERVER_IP \
    --tls-san $SERVER_IP \
    --advertise-address $SERVER_IP \
    --flannel-iface enp0s8" sh -
```

This installs K3s in its default mode, which is **server (controller)
mode** — there's no special "install as server" flag; K3s installs as a
server unless you tell it `K3S_URL`/agent mode (which is exactly what the
worker script does differently). The four flags matter individually:

| Flag | Why it's needed |
| :--- | :--- |
| `--write-kubeconfig-mode 644` | By default the generated `k3s.yaml` is readable only by root (`600`). `644` makes it world-readable so our later `cp` to the `vagrant` user's home isn't blocked by permissions. |
| `--node-ip $SERVER_IP` | Without this, K3s might auto-pick the NAT adapter's IP (`10.0.2.15`) as the node's identity instead of our private-network IP `.110`. This flag pins it correctly. |
| `--tls-san $SERVER_IP` | Adds `192.168.56.110` to the TLS certificate's list of valid names. Without it, connecting to the API server via that IP would fail certificate validation. |
| `--advertise-address $SERVER_IP` | Tells other cluster members (the worker) which IP to reach the API server on. |
| `--flannel-iface enp0s8` | K3s bundles **Flannel** as its pod networking layer. It needs to know *which* network interface to route pod traffic over. VMs have two interfaces: the NAT adapter and our private-network adapter (`enp0s8`, as covered in [vir_switch.md](vir_switch.md)). Without this flag, Flannel might pick the wrong one and server↔worker pod traffic would silently fail. |

```bash
while ! systemctl is-active --quiet k3s
do ... done
```
Waits (retry pattern from §1.3) until the `k3s` systemd service is actually
up before trying to use it — installing doesn't mean *running yet*.

```bash
STATUS=$(k3s kubectl get nodes)
if echo "$STATUS" | grep -qw "Ready"
then break
fi
```
`k3s kubectl` is K3s's **bundled** copy of `kubectl` (so this line works
even before a separate `kubectl` binary is installed). We loop until the
node shows up as `Ready` in the node list — right after the service starts,
the node can briefly show `NotReady` while kubelet finishes registering.
`grep -qw "Ready"` (`-w` = whole word) is important: without `-w`, grep
would treat `NotReady` as a match too, since `NotReady` *contains* the
substring `Ready` — a classic grep bug.

```bash
sudo chmod 644 /var/lib/rancher/k3s/server/node-token
```
The join token file is created readable only by root. The **worker** node
will later SSH in as the `vagrant` user (not root) to read this file — so
we relax the permission to `644` (world-readable) ahead of time.

```bash
sudo mkdir -p /home/vagrant/.kube
sudo cp /etc/rancher/k3s/k3s.yaml /home/vagrant/.kube/config
sudo chown vagrant:vagrant /home/vagrant/.kube/config
sudo chmod 600 /home/vagrant/.kube/config
```
`kubectl` (and `k3s kubectl`) look for credentials at `~/.kube/config` by
default. The real config lives at `/etc/rancher/k3s/k3s.yaml`, owned by
root. We copy it into the `vagrant` user's home, hand ownership to
`vagrant`, and lock permissions back down to `600` (owner read/write only —
this file contains admin credentials, so it shouldn't stay world-readable
like the token did). After this, `vagrant ssh abdeel-oS` then `kubectl get
nodes` works with **no `sudo` and no manual config flag**.

---

## 3. Walkthrough: `k3s_agent_install.sh`

```bash
SERVER_IP="192.168.56.110"
WORKER_IP="192.168.56.111"
SSH_KEY="/vagrant/.vagrant/machines/abdeel-oS/virtualbox/private_key"

sleep 30
```
A flat 30-second pause before doing anything. This isn't a retry loop — it's
just giving the server VM a head start, since Vagrant boots the worker VM
right after the server *finishes provisioning*, but the K3s API server
inside it can take a little longer to be fully reachable over SSH. (You
could defend this as "a crude wait"; the SSH retry loop right after is the
*real* safety net — this `sleep` just reduces wasted retry attempts.)

```bash
while ! ssh -o ConnectTimeout=5 -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -i $SSH_KEY vagrant@$SERVER_IP "exit"
do ... done
```
Retries an SSH connection until it succeeds. The three `-o` options:

| Option | Why |
| :--- | :--- |
| `ConnectTimeout=5` | Don't hang forever if the server isn't listening yet — fail fast (5s) so the retry loop can try again quickly. |
| `StrictHostKeyChecking=no` | Normally SSH stops and asks *"are you sure you want to connect to this new host?"* the first time. In an unattended script there's no human to answer that prompt, so we disable it. |
| `UserKnownHostsFile=/dev/null` | Don't bother saving this host's key to `~/.ssh/known_hosts` either — this VM is disposable/ephemeral, no point tracking its identity long-term. |

`-i $SSH_KEY` picks the specific private key Vagrant auto-generated for
this VM pair, found on the `/vagrant` shared folder (the host's `p1/`
directory, mounted into both VMs automatically by Vagrant). This is what
"SSH with no password" from the subject actually means in practice — key
auth, not a typed password. Running `"exit"` as the remote command is just
the cheapest possible way to test *"can I successfully log in?"* without
doing any real work.

```bash
NODE_TOKEN=$(ssh ... vagrant@$SERVER_IP "sudo cat /var/lib/rancher/k3s/server/node-token")
```
Runs `sudo cat <token file>` **on the server, over SSH**, and captures the
printed token text into `NODE_TOKEN` on the worker. This is the SSH-based
retrieval described in [learning_session_notes.md §4B](../learning_session_notes.md).
(Note it still says `sudo cat` even though we already `chmod 644`'d the file
in the server script — the `sudo` here is harmless/defensive, since `644`
alone would already let the `vagrant` user read it without `sudo`.)

```bash
curl -sfL https://get.k3s.io | \
    K3S_URL="https://$SERVER_IP:6443" \
    K3S_TOKEN="$NODE_TOKEN" \
    INSTALL_K3S_EXEC="--node-ip $WORKER_IP --flannel-iface enp0s8" \
    sh -
```
Same installer as the server, but two new environment variables change its
behavior entirely: **setting `K3S_URL` is what tells the installer "install
as an agent (worker) and join *this* existing cluster" instead of starting a
new server.** `K3S_TOKEN` is the credential proving we're allowed to join —
this is the exact string we just fetched over SSH. `6443` is K3s's default
API server port. `--node-ip` and `--flannel-iface` mirror the same reasoning
as the server script, just with the worker's own IP.

```bash
while ! systemctl is-active --quiet k3s-agent
do ... done
```
Same retry pattern as before, but watching `k3s-agent` — a **different**
systemd service name on the worker (the server runs `k3s`, the worker runs
`k3s-agent`; know this distinction, it's an easy question to get asked).

---

## 4. Why the scripts run in this order

Vagrant provisions VMs top-to-bottom as written in the `Vagrantfile`: server
first, worker second. This ordering is *load-bearing*, not incidental — the
worker script's very first real action (after the 30s sleep) is SSHing into
the server to read a token that **only exists once the server has finished
installing**. If the order were reversed, the SSH retry loop would spin for
200 seconds and then fail outright, because there'd be nothing listening on
`192.168.56.110:22` yet.

```
 1. vagrant up
 2. boots abdeel-oS  ──► runs k3s_server_install.sh
                          - installs k3s (server mode)
                          - waits for service + Ready node
                          - opens up node-token permissions
                          - sets up kubeconfig for `vagrant` user
 3. boots abdeel-oSW ──► runs k3s_agent_install.sh
                          - sleeps 30s, then SSHes into .110
                          - reads the node-token over that SSH session
                          - installs k3s (agent mode) using that token
                          - joins the cluster at https://192.168.56.110:6443
```

---

## 5. Likely defense questions

**Q: Why `set -e` instead of checking every command's exit status manually?**
A: It's the standard, idiomatic way to make a bash script "fail fast" —
one line covers every command in the file instead of repeating error checks.

**Q: What happens if you remove `--flannel-iface enp0s8`?**
A: K3s might bind pod networking to the wrong NIC (e.g. the NAT adapter),
so pods on different nodes wouldn't be able to reach each other even though
the nodes themselves show `Ready` — a subtle, hard-to-diagnose failure.

**Q: Why is there a `sleep 30` *and* a retry loop for SSH — isn't that redundant?**
A: The `sleep` is a coarse head start to avoid burning through retry
attempts needlessly; the retry loop is the actual correctness guarantee.
You could delete the `sleep` and it would still work — it would just take
a few more 10-second SSH retries to succeed.

**Q: Why does the worker need SSH at all instead of some other way to get the token?**
A: The two VMs are isolated on a private virtual switch with no shared
filesystem (see [vir_switch.md](vir_switch.md)) — SSH is the only channel
the worker has into the server, and it's exactly what the subject calls
"connect with SSH with no password," done here programmatically with
Vagrant's auto-generated key pair instead of interactively.

**Q: What's the difference between `k3s` and `k3s-agent` as systemd service names?**
A: `k3s` = the installer running in **server (control-plane) mode**; used
only on the server VM. `k3s-agent` = the installer running in **agent
(worker) mode**, decided purely by whether `K3S_URL` was set during
install; used only on the worker VM.

**Q: Why `chmod 644` the token but `chmod 600` the kubeconfig?**
A: The token needs to be *readable by another (unprivileged) SSH session* —
it's a shared secret meant to be handed to exactly one other trusted party
(the worker), so `644` is a deliberate, temporary loosening. The kubeconfig
holds full **admin** cluster credentials for interactive use by the
`vagrant` user only, so it's locked to `600` (owner-only), matching how
SSH private keys and other credential files are conventionally protected.

**Q: What would you see if `--tls-san` were missing and you tried `kubectl
--server=https://192.168.56.110:6443`?**
A: A TLS/certificate validation error — the server's cert wouldn't list
that IP as a valid identity, even though the server is reachable at that
address.

---

## 6. Test yourself

1. Explain, without looking, what `curl -sfL https://get.k3s.io |
   INSTALL_K3S_EXEC="..." sh -` does in one sentence.
2. What single environment variable is the deciding factor between K3s
   installing in server mode vs. agent mode?
3. Why does `grep -qw "Ready"` behave differently from `grep -q "Ready"`
   here, and which bug does `-w` avoid?
4. If you deleted the `while ! systemctl is-active --quiet k3s` retry loop
   entirely, what specific kind of failure would you expect to start seeing,
   and why would it be intermittent rather than consistent?

<details>
<summary>Answers</summary>

1. It downloads the official K3s installer script and immediately executes
   it, passing extra flags to the underlying `k3s` process through the
   `INSTALL_K3S_EXEC` environment variable.
2. `K3S_URL` — if it's set (pointing at an existing server), the installer
   installs in agent mode and joins that cluster; if unset, it installs in
   server mode.
3. `grep -q "Ready"` would also match the substring `Ready` inside the word
   `NotReady`, incorrectly treating a not-ready node as ready. `grep -qw`
   only matches `Ready` as a standalone word, so `NotReady` doesn't match.
4. Intermittent "command not found"/"connection refused"-style failures on
   whatever line runs right after the install — the script would sometimes
   work (if the service happens to already be up) and sometimes fail,
   because it's racing against systemd finishing the service startup
   instead of waiting for it deterministically.

</details>
