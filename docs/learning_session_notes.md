# 🧠 IoT Kubernetes & Vagrant Cluster Learning Notes

This document contains a structured compilation of the explanations, concepts, and architectural decisions discussed during our learning session. It covers Vagrant networking, virtual switches, NAT vs. Bridged network configurations, and the mechanics of the K3s server/agent installation scripts.

---

## 📋 1. Project Requirements Overview (Inception-of-Things)

The **Inception-of-Things (IoT)** project is a hands-on introduction to Kubernetes administration, multi-node deployments, and GitOps workflows using **Vagrant**, **K3s** (a lightweight Kubernetes distribution), **K3d**, and **Argo CD**.

### Project Structure
```text
.
├── p1/
│   ├── Vagrantfile
│   ├── scripts/      # Shell scripts for VM setup / K3s install
│   └── confs/        # Kubernetes configs
├── p2/
│   ├── Vagrantfile
│   ├── scripts/
│   └── confs/
├── p3/
│   ├── scripts/      # Installation scripts (Docker, K3d, kubectl, etc.)
│   └── confs/        # Kubernetes manifest files (YAMLs)
└── bonus/            # Optional bonus configs/scripts
```

---

## 🌐 2. Vagrant Networking Options

Vagrant supports three primary types of networking configurations. Below is a detailed breakdown of each type, followed by the justification for choosing a `private_network`.

### A. Port Forwarding (`forwarded_port`)
* **How it works:** Maps a specific port on your physical host machine to a port on the guest VM.
* **Example:** `config.vm.network "forwarded_port", guest: 80, host: 8080`
* **Use Case:** Exposing a single web application inside the VM to your host browser.
* **Limitation:** VM-to-VM direct communication using dedicated IP addresses is not natively supported.

### B. Private Network (`private_network`) — *Chosen Option*
* **How it works:** Corresponds to VirtualBox's **Host-Only Networking**. It creates a virtual switch on your host machine. Both the host and guest VMs get virtual network interfaces connected to this switch.
* **Use Case:** Building isolated environments (like multi-node Kubernetes clusters) where VMs need stable, static IPs to talk to each other without exposing them to the external physical network.

### C. Public Network (`public_network`) / Bridged
* **How it works:** The VM acts as a full physical device on the same local network as your host machine.
* **Use Case:** When other physical machines on your home/office Wi-Fi or LAN need to access services running inside your VMs.
* **Limitation:** Security vulnerability (the VM is exposed to anyone on the same network) and dependence on a DHCP server.

---

## 🔌 3. Deep Dive: Virtual Switches & Network Modes

### What is a Virtual Switch (vSwitch)?
A **virtual switch** is a software equivalent of a physical hardware network switch. 
1. **Physical Analogy:** If you connect two computers via Ethernet cables to a physical network switch, the switch routes data packets directly between them.
2. **Software implementation:** VirtualBox creates a software-defined switch on your host machine. When you assign IPs like `192.168.56.110` (Server) and `192.168.56.111` (Worker), VirtualBox plugs their virtual network adapters into this virtual switch, allowing fast, local packet routing without ever leaving your machine's CPU/RAM.

### NAT vs. Bridged Mode
| Feature | NAT (Network Address Translation) | Bridged (Public Network) |
| :--- | :--- | :--- |
| **How it Works** | VirtualBox acts as a router/firewall. The VM hides behind the host's IP. | The VM bypasses the host's router rules and connects directly to the LAN. |
| **IP Address** | Assigned internally by VirtualBox (typically `10.0.2.15`). | Assigned by your local physical router (e.g., `192.168.1.X`). |
| **VM-to-Internet** | Yes, transparent outbound access. | Yes, direct outbound access. |
| **External to VM** | No (unless port-forwarding is configured). | Yes, any device on your Wi-Fi/LAN can ping/connect to the VM. |
| **Use Case** | Internet access for package installs without exposing the VM. | Exposing a VM as a server to the entire local network. |

---

## 🛠️ 4. K3s Cluster Provisioning & Configuration

Evaluators check your understanding of the cluster initialization logic. Here is the breakdown of the mechanics of K3s.

### A. The K3s Token
When the K3s Server starts up, it generates a unique, cryptographic string (the **join token**) and saves it to:
`/var/lib/rancher/k3s/server/node-token`

* **Why we need it:** The token serves as a shared secret key. When a Worker Node attempts to connect to the Server, it must present this token to prove it is authorized to join the cluster.

### B. SSH-Based Token Retrieval
In the agent installation script (`k3s_agent_install.sh`), the Worker retrieves the token using:
```bash
NODE_TOKEN=$(ssh $SSH_OPTS vagrant@${SERVER_IP} "sudo cat /var/lib/rancher/k3s/server/node-token")
```
* **Why SSH?** Because the VMs are isolated inside the private network, the Worker cannot read the Server's file system directly. Using the SSH private key generated by Vagrant (located on the shared `/vagrant` host mount at `/vagrant/.vagrant/machines/abdeel-oS/virtualbox/private_key`), the Worker securely connects to the Server, prints the token file, and saves it into a local variable.

### C. Key Paths Explained
* **`/etc/rancher/k3s/k3s.yaml`**: The cluster's master configuration and admin credential file (containing client certificates). It is owned by `root` with `600` permissions for security.
* **`/home/vagrant/.kube/config`**: A copy of the administrative credentials placed in the `vagrant` user's home folder. This allows you to run `kubectl` commands as the default `vagrant` user without typing `sudo` every time.

---

## 🔍 5. Verification Blueprint
To verify the health of the cluster after running `vagrant up`, follow these commands:

1. **Verify Nodes:**
   ```bash
   kubectl get nodes -o wide
   ```
   *Expected Output:* Both `abdeel-oS` and `abdeel-oSW` nodes should show a `Ready` status.
   
2. **Verify System Services:**
   ```bash
   kubectl get pods -n kube-system
   ```
   *Expected Output:* K3s system components (CoreDNS, Metrics Server, Local Path Provisioner) should be running successfully.

For a full step-by-step verification pipeline (including test deployments and state teardowns), refer to [docs/testing_guide.md](file:///home/fury/Desktop/1337/IOT/docs/testing_guide.md).
