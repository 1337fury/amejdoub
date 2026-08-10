# 🔌 Understanding Switches & Virtual Switches (from scratch)

Goal: by the end of this doc you should be able to explain, in your own words,
what a switch does, why it's different from a hub or a router, and exactly
what VirtualBox is doing when it creates the "virtual switch" behind your
`private_network` in [p1/Vagrantfile](../../p1/Vagrantfile).

---

## 1. Start with the physical world

Imagine 4 computers in a room, each with an Ethernet cable. You need a box to
plug all 4 cables into so they can talk to each other. Three kinds of boxes
could do this job, and they behave very differently:

| Device | OSI Layer | How it moves data | Smart? |
| :--- | :--- | :--- | :--- |
| **Hub** | Layer 1 (Physical) | Repeats every incoming signal out to *all* other ports | No — pure electrical repeater |
| **Switch** | Layer 2 (Data Link) | Reads the destination **MAC address** of each frame and sends it only to the port that device is on | Yes — learns and forwards intelligently |
| **Router** | Layer 3 (Network) | Reads the destination **IP address** and moves packets *between different networks* | Yes — routes, doesn't just forward |

The key distinction for this doc:

- A **switch** connects devices *within the same local network* (same subnet).
  It does not know or care about IP addresses — it works with MAC addresses.
- A **router** connects *different* networks together (e.g., your LAN to the
  Internet), which is why your home "router" is really a router+switch+NAT
  device combined into one box.

**Analogy:** A switch is like a smart mail sorter inside one office building —
it knows which desk (port) each employee (device) sits at and delivers mail
directly to them. A router is the postal service between buildings.

---

## 2. How a switch actually decides where to send a frame

A switch builds a **MAC address table** (also called a forwarding table) by
watching traffic:

1. Frame arrives on Port 3, with source MAC `AA:AA` and destination MAC `BB:BB`.
2. The switch records: *"MAC `AA:AA` lives on Port 3"* — this is **learning**.
3. The switch checks its table for `BB:BB`.
   - **Known** → forward the frame *only* to that specific port.
   - **Unknown** → **flood** the frame out every port except the one it came
     from (like a hub, but only as a fallback, and only until it learns).
4. Over time the switch learns where every device is, and traffic becomes
   fully point-to-point instead of broadcast.

This is why switches are efficient: two devices talking to each other don't
interrupt every other device on the network, unlike with a hub.

---

## 3. Now: what is a *virtual* switch?

A **virtual switch (vSwitch)** does exactly the same job — learn MAC
addresses, forward frames intelligently — except it's implemented **entirely
in software**, running inside your hypervisor (VirtualBox, in your case)
instead of as a physical chip in a metal box.

Nothing conceptually changes. What changes is *what gets plugged into it*:

| Physical world | Virtual world |
| :--- | :--- |
| Ethernet cable | Virtual network adapter (vNIC) inside a VM |
| Physical switch chip | Software switching logic inside VirtualBox |
| Devices in a room | Virtual machines on your host |

When VirtualBox creates a **Host-Only Network**, it does two things:

1. Creates a **virtual switch** in software.
2. Creates a **virtual host-only adapter** on your *host* machine and plugs
   it into that same virtual switch, alongside every VM's virtual NIC that
   joins that network.

That's the whole trick: your host and your VMs each get a virtual "cable"
into a switch that only exists in RAM, entirely inside VirtualBox's process.
No physical NIC or physical LAN is ever touched.

---

## 4. Mapping this onto YOUR project

In [p1/Vagrantfile](../../p1/Vagrantfile) you have:

```ruby
server.vm.network "private_network", ip: "192.168.56.110"
worker.vm.network "private_network", ip: "192.168.56.111"
```

`private_network` in Vagrant = VirtualBox's **Host-Only Networking**. Here's
what's actually happening under the hood when `vagrant up` runs:

```
                     ┌───────────────────────────────────┐
                     │      VirtualBox Virtual Switch     │
                     │        (host-only network)         │
                     │                                     │
   Host ─────────────┤  vboxnet0                           │
   192.168.56.1      │  (host's port on the switch)        │
                     │                                     │
   abdeel-oS ────────┤  enp0s8 → 192.168.56.110            │
   (K3s server)      │                                     │
                     │                                     │
   abdeel-oSW ───────┤  enp0s8 → 192.168.56.111            │
   (K3s worker)      │                                     │
                     └───────────────────────────────────┘
```

- Every plug into that box (`vboxnet0` on the host, `enp0s8` on each VM) is a
  **virtual network interface**.
- The **virtual switch** is the reason `192.168.56.110` and `192.168.56.111`
  can reach each other directly and fast (no packets ever leave your laptop's
  RAM) — this is exactly what your `k3s_agent_install.sh` script relies on
  when it SSHes from the worker to `192.168.56.110` to fetch the join token.
- It's **isolated**: nothing outside your host (no other device on your Wi-Fi)
  can see this switch or these IPs, because the virtual switch has no
  physical uplink. That isolation is precisely *why* this mode was chosen
  over `public_network` (bridged) — see the comparison table in
  [learning_session_notes.md](../learning_session_notes.md#-2-vagrant-networking-options).

---

## 5. Why not just use NAT for everything?

This is the question that usually causes the confusion, so let's separate
the two concerns explicitly:

- **NAT** answers: *"How does a VM reach the Internet?"* Each VM gets a
  private, VirtualBox-internal IP (`10.0.2.15`) and VirtualBox rewrites
  ("translates") its packets to look like they came from the host. VMs
  **cannot** see each other under plain NAT — each VM has its own isolated
  NAT instance by default.
- **Virtual switch (Host-Only/private_network)** answers: *"How do my VMs
  talk to each other and to the host, with predictable IPs?"* This has
  nothing to do with Internet access.

That's why real setups (including yours) often use **both at once**: a NAT
adapter (adapter 1, automatic, for `apt`/`curl` to work) *and* a private
network adapter (adapter 2, `enp0s8`, for cluster-internal traffic) on the
same VM. Your Vagrantfile relies on the default NAT adapter for internet
access, and the `private_network` line adds the second adapter that plugs
into the virtual switch.

---

## 6. Quick recap — say these out loud

- A switch forwards by **MAC address**, within **one network**. A router
  forwards by **IP address**, **between networks**.
- A switch is "smart" because it **learns** which port each MAC address is on
  and stops flooding once it knows.
- A **virtual switch** is the exact same behavior, implemented in software by
  the hypervisor instead of in a physical chip.
- VirtualBox's **Host-Only Network** = a virtual switch + a virtual adapter
  on the host, and it's what Vagrant's `private_network` uses.
- NAT and the virtual switch solve **different problems**: Internet access
  vs. VM-to-VM communication. Your cluster needs both.

## 7. Test yourself

Try answering these without scrolling back up:

1. If two VMs are on the same virtual switch but the switch hasn't seen
   traffic from VM B yet, what does the switch do with a frame addressed to
   VM B's MAC?
2. Why can't your worker node just read the server's `node-token` file
   directly from disk, and why does the virtual switch matter for the
   SSH-based workaround in `k3s_agent_install.sh`?
3. Why does giving each VM a NAT adapter *and* a private-network adapter make
   sense, instead of using just one or the other?

<details>
<summary>Answers</summary>

1. It **floods** the frame out every port except the one it arrived on
   (since it doesn't yet know which port VM B is on), then learns VM B's
   location from VM B's next reply and stops flooding for future frames.
2. Each VM is its own isolated machine with its own filesystem — there is no
   shared disk. The virtual switch is what gives the worker's `enp0s8`
   interface a network path to reach `192.168.56.110:22` at all, so it can
   SSH in and read the token remotely instead of locally.
3. The NAT adapter is what lets `curl https://get.k3s.io` and `apt` work
   (outbound Internet access). The private-network adapter is what gives the
   VMs stable, host-only IPs to reach each other for K3s server↔agent
   traffic. Neither adapter alone covers both needs.

</details>
