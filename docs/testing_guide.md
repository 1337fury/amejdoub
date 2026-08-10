# K3s Vagrant Cluster Testing Guide

This guide provides step-by-step instructions to boot, verify, and test your multi-node K3s Kubernetes cluster configured in the `p1` directory.

---

## 📋 Prerequisites

Before starting, ensure you have the following installed on your host system:
* **Vagrant** (v2.2+ recommended)
* **VirtualBox** (v6.1+)
* **VirtualBox Extension Pack** (optional, but recommended)

---

## 🚀 Step 1: Boot the Cluster

1. Open your host terminal and navigate to the `p1` directory:
   ```bash
   cd /home/fury/Desktop/1337/IOT/p1
   ```

2. Start the VMs using Vagrant:
   ```bash
   vagrant up
   ```
   *Vagrant will read the `Vagrantfile`, download the `ubuntu/focal64` box (if not cached), boot `abdeel-oS` (Server), run `k3s_server_install.sh`, and then boot `abdeel-oSW` (Worker) and run `k3s_agent_install.sh`.*

---

## 🔍 Step 2: Verify the Server Node (`abdeel-oS`)

1. Connect to the Server VM via SSH:
   ```bash
   vagrant ssh abdeel-oS
   ```

2. Inside the Server VM, check if `kubectl` is available and configured properly:
   ```bash
   kubectl cluster-info
   ```

3. View the cluster nodes:
   ```bash
   kubectl get nodes -o wide
   ```
   **Expected Output:**
   At this stage, you should see both nodes listed. The output should look similar to:
   ```text
   NAME         STATUS   ROLES                  AGE    VERSION        INTERNAL-IP
   abdeel-oS    Ready    control-plane,master   2m     v1.2X.X+k3s1   192.168.56.110
   abdeel-oSW   Ready    <none>                 30s    v1.2X.X+k3s1   192.168.56.111
   ```

4. Verify that core Kubernetes components are running:
   ```bash
   kubectl get pods -n kube-system
   ```

---

## ⚙️ Step 3: Verify the Worker Node (`abdeel-oSW`)

1. In a new terminal window on your host (or after exiting the server VM), navigate to `p1/` and SSH into the worker:
   ```bash
   vagrant ssh abdeel-oSW
   ```

2. Verify that the K3s agent service is active and running:
   ```bash
   sudo systemctl status k3s-agent
   ```
   **Expected Output:**
   You should see `Active: active (running)` in the systemd status log.

3. Exit the worker VM session:
   ```bash
   exit
   ```

---

## 🧪 Step 4: Run a Test Workload (Pod Scheduling)

Let's deploy a test application on the cluster to confirm that workloads can be successfully scheduled across both the server and worker nodes.

1. SSH back into the Server node:
   ```bash
   vagrant ssh abdeel-oS
   ```

2. Create a test Nginx deployment with 2 replicas:
   ```bash
   kubectl create deployment nginx-test --image=nginx --replicas=2
   ```

3. Monitor the deployment status:
   ```bash
   kubectl get deployment nginx-test -w
   ```

4. Check which nodes the pods are running on:
   ```bash
   kubectl get pods -o wide
   ```
   *You should see one Nginx pod scheduled on `abdeel-oS` and the other on `abdeel-oSW` (or distributed automatically).*

5. Clean up the test deployment:
   ```bash
   kubectl delete deployment nginx-test
   ```

6. Exit the server VM session:
   ```bash
   exit
   ```

---

## 🛑 Step 5: Shut Down or Clean Up

When you are done testing, manage your VM states from the `p1/` directory on your host:

* **To pause/suspend the VMs** (saves memory/state):
  ```bash
   vagrant suspend
   ```

* **To shut down the VMs gracefully**:
  ```bash
   vagrant halt
   ```

* **To completely delete the VMs** (wipes all configurations and databases to start fresh):
  ```bash
   vagrant destroy -f
   ```
