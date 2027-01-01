# P3 Daily Commands Cheat Sheet

This is the daily command sheet for P3. Use it as a training routine, not as a list to copy blindly.

The project has several layers:

~~~text
VM → Docker → k3d → Kubernetes → Argo CD → Git repository
~~~

When something fails, identify the layer first. A Kubernetes command cannot work if the cluster does not exist; an Argo CD sync cannot work if the Git repository or application definition is wrong.

---

## 1. The daily learning method

For every command:

1. Predict what you expect before running it.
2. Run the command.
3. Compare the output with your prediction.
4. Explain what the output proves.
5. Teach it back aloud as if defending it in the evaluation.

Use this sentence:

> I ran 'COMMAND' to verify 'THING'. I expected 'EXPECTED_RESULT'. The output shows 'OBSERVATION', which means 'CONCLUSION'.

---

## 2. Ten-second daily health check

Run these after entering the P3 VM:

~~~bash
hostname
docker ps
k3d cluster list
kubectl config current-context
kubectl get nodes -o wide
kubectl get namespaces
kubectl get pods -A
~~~

| Command | What it checks | Healthy observation |
|---|---|---|
| 'hostname' | You are in the expected VM | The P3 hostname appears |
| 'docker ps' | Docker daemon and containers | k3d containers are running |
| 'k3d cluster list' | k3d knows about the cluster | 'iot-p3' shows '1/1' server |
| 'kubectl config current-context' | kubectl has a selected cluster | 'k3d-iot-p3' |
| 'kubectl get nodes -o wide' | Kubernetes API and node readiness | The node is 'Ready' |
| 'kubectl get namespaces' | Basic Kubernetes API access | Namespaces are listed |
| 'kubectl get pods -A' | System workloads | System pods are 'Running' or expected jobs are 'Completed' |

Before running the check, answer:

- Which command verifies Docker rather than Kubernetes?
- Which command proves that kubectl is pointed at the P3 cluster?
- Why can Docker containers be running while 'kubectl get nodes' still fails?
- Why can a node be 'Ready' while an application pod is unhealthy?

---

## 3. Running P3 and checking the VM

P3 does not use Vagrant. Create the Linux VM yourself, open a terminal in it, and run everything from the p3 folder:

~~~bash
cd p3
make            # install the tools, then create the cluster and deploy
make status     # nodes, Argo CD application, app pods
make test       # curl http://localhost:8888/
~~~

Useful lifecycle commands:

~~~bash
make setup      # create the cluster and deploy, tools already installed
make clean      # delete the cluster
make re         # delete the cluster and set it up again
~~~

'make clean' is destructive. It removes the cluster, but not project files. Do not use it as a routine health check.

Check the VM itself:

~~~bash
hostname
whoami
cat /etc/os-release
ip a
df -h
free -h
~~~

These answer different questions:

- 'hostname': which machine am I controlling?
- 'whoami': which Linux user am I?
- 'cat /etc/os-release': which OS is installed?
- 'ip a': which interfaces and addresses exist?
- 'df -h': is disk space exhausted?
- 'free -h': is memory exhausted?

Prediction: if the VM terminal works but 'docker ps' fails, which layer is broken?

---

## 4. Docker commands

### Installation and daemon checks

~~~bash
docker --version
sudo systemctl status docker
sudo systemctl is-active docker
groups
getent group docker
~~~

The Docker client talks to the Docker daemon. The daemon must be running, and your user must have permission to access it.

If the user was recently added to the docker group:

~~~bash
newgrp docker
~~~

### Container inspection

~~~bash
docker ps
docker ps -a
docker images
docker network ls
docker info
~~~

- 'docker ps': running containers only.
- 'docker ps -a': running and stopped containers.
- 'docker images': locally available images.
- 'docker network ls': Docker networks, including the k3d network.
- 'docker info': daemon-level information.

### Safe Docker experiment

~~~bash
docker run hello-world
docker ps
docker ps -a
~~~

'hello-world' normally prints a message and exits. Therefore it may appear in 'docker ps -a' but not in 'docker ps'.

This teaches:

- container exists does not mean container is running;
- a container is an isolated process, not automatically a permanent service.

### Inspect k3d containers

~~~bash
docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
docker inspect k3d-iot-p3-server-0
docker inspect k3d-iot-p3-serverlb
~~~

Look for the K3s server container, the load-balancer/proxy container, their images, statuses, and published API port.

Prediction: why does kubectl normally use the k3d load balancer rather than the internal container IP?

---

## 5. k3d cluster commands

~~~bash
k3d version
k3d cluster list
k3d node list
k3d cluster get iot-p3
~~~

These describe the k3d management layer.

Create the cluster only if it does not already exist:

~~~bash
k3d cluster create iot-p3 -p "8888:8888@loadbalancer"
~~~

Do not repeat the create command when the cluster already exists.

Reset a disposable learning cluster only when you intentionally want a reset:

~~~bash
k3d cluster delete iot-p3
k3d cluster create iot-p3 -p "8888:8888@loadbalancer"
~~~

After deletion, Kubernetes objects inside the cluster are gone. Git files remain on disk, but resources must be applied again or recovered by Argo CD.

Mental model:

- k3d creates and manages K3s nodes as Docker containers.
- K3s is the Kubernetes distribution running inside those containers.
- kubectl communicates with the Kubernetes API exposed by K3s.
- Docker is the lower-level container engine used by this local setup.

---

## 6. kubectl context and connection

~~~bash
kubectl config get-contexts
kubectl config current-context
kubectl config view --minify
kubectl cluster-info
kubectl version --client
kubectl api-resources
~~~

Meaning:

- 'config get-contexts': all known cluster connection profiles.
- 'current-context': the profile selected now.
- 'config view --minify': details of only the selected profile.
- 'cluster-info': whether kubectl reaches the Kubernetes API.
- 'api-resources': resource types understood by this API server.

Expected context:

~~~text
k3d-iot-p3
~~~

If no context is selected, kubectl may try 'http://localhost:8080'. That usually means the kubeconfig/context is missing or not selected.

To inspect the active kubeconfig path:

~~~bash
echo "$KUBECONFIG"
kubectl config view
~~~

Do not publish kubeconfig contents; they can contain credentials.

---

## 7. Kubernetes cluster inspection

### Nodes and namespaces

~~~bash
kubectl get nodes
kubectl get nodes -o wide
kubectl describe node <node-name>
kubectl get namespaces
~~~

A node being 'Ready' means the control plane considers it able to accept workloads. It does not prove every application is healthy.

### Workloads everywhere

~~~bash
kubectl get all -A
kubectl get pods -A
kubectl get pods -A -o wide
kubectl get events -A --sort-by=.lastTimestamp
~~~

'-A' means all namespaces. Use wide output for pod IP and node placement. Use events for image-pull failures, scheduling problems, mount errors, and failed probes.

### Read one object deeply

~~~bash
kubectl describe pod <pod-name> -n <namespace>
kubectl describe deployment <deployment-name> -n <namespace>
kubectl describe service <service-name> -n <namespace>
kubectl logs <pod-name> -n <namespace>
kubectl logs <pod-name> -n <namespace> --previous
~~~

'--previous' is useful after a container restart.

### Follow the resource relationship

~~~bash
kubectl get deployment -n dev
kubectl get replicaset -n dev
kubectl get pods -n dev -o wide --show-labels
kubectl get service -n dev
kubectl get endpointslice -n dev
~~~

Mental chain:

~~~text
Deployment → ReplicaSet → Pods → labels → Service selector → EndpointSlices
~~~

Prediction: if a Service has no EndpointSlices containing pod IPs, what should happen to traffic sent to its ClusterIP?

---

## 8. Namespaces for P3

Create the namespaces once:

~~~bash
kubectl create namespace argocd
kubectl create namespace dev
~~~

If they already exist, 'AlreadyExists' is expected and harmless.

Verify:

~~~bash
kubectl get namespaces
kubectl get namespace argocd dev
~~~

Inspect separately:

~~~bash
kubectl get all -n argocd
kubectl get all -n dev
kubectl get pods -n argocd
kubectl get pods -n dev
kubectl get deployments -n dev
kubectl get services -n dev
~~~

Why two namespaces?

- 'argocd' contains the Argo CD control-plane components.
- 'dev' contains the application managed by Argo CD.

Prediction: if an app pod is missing, should you inspect only 'dev', only 'argocd', or both? Explain what each namespace can tell you.

---

## 9. Argo CD inspection

Use these after Argo CD is installed.

### Kubernetes-side inspection

~~~bash
kubectl get pods -n argocd
kubectl get services -n argocd
kubectl get deployments -n argocd
kubectl get applications -n argocd
~~~

An Argo CD Application is a Kubernetes custom resource:

~~~bash
kubectl get application <app-name> -n argocd -o yaml
kubectl describe application <app-name> -n argocd
~~~

Look for repository URL, target revision, path, destination namespace, sync status, health status, conditions, and errors.

### Argo CD CLI

~~~bash
argocd version --client
argocd app list
argocd app get <app-name>
argocd app history <app-name>
~~~

Common meanings:

- 'Synced': live objects match the desired manifests from Git.
- 'OutOfSync': Git and the live cluster differ.
- 'Healthy': resources function according to health checks.
- 'Progressing': Argo CD is waiting for a transition.
- 'Degraded': one or more resources are unhealthy.

Synced does not automatically mean Healthy. Argo CD can apply a broken manifest successfully.

---

## 10. GitOps v1 to v2 practice

Core loop:

~~~text
Git change → Argo CD notices → Kubernetes objects update → new Pods roll out
~~~

### Inspect before editing

Run from the repository checkout:

~~~bash
git status
git log --oneline -5
grep -R 'image:' -n .
~~~

Inspect the application manifest:

~~~bash
grep 'image:' path/to/deployment.yaml
git diff -- path/to/deployment.yaml
~~~

Before changing v1 to v2, answer:

- Which file defines the desired image?
- Which namespace receives the Deployment?
- Which controller owns the Pods?
- How will I prove the new image is running?

### Review and commit

~~~bash
git diff
git add path/to/deployment.yaml
git commit -m "Update application to v2"
git push
~~~

Do not use 'git add .' automatically before inspecting the working tree; it may include unrelated files.

### Observe reconciliation

~~~bash
argocd app get <app-name>
kubectl get deployment <deployment-name> -n dev
kubectl get pods -n dev -o wide
kubectl rollout status deployment/<deployment-name> -n dev
kubectl describe deployment <deployment-name> -n dev
~~~

Check the actual image on Pods:

~~~bash
kubectl get pods -n dev -o jsonpath='{range .items[*]}{.metadata.name}{" -> "}{.spec.containers[*].image}{"\n"}{end}'
~~~

Explain this chain:

~~~text
Deployment YAML in Git
  ↓
Argo CD Application source/path
  ↓
Kubernetes Deployment
  ↓
ReplicaSet
  ↓
Pods using the v2 image
~~~

Do not hide the GitOps lesson with a direct live edit:

~~~bash
kubectl set image deployment/<deployment-name> <container-name>=<image>
~~~

That bypasses Git and can make the live cluster differ from the source of truth.

---

## 11. Troubleshooting ladder

When a command fails, go from bottom to top.

### Layer 1: VM

~~~bash
hostname
ip a
df -h
free -h
~~~

Question: am I in the correct running VM with enough resources?

### Layer 2: Docker

~~~bash
sudo systemctl is-active docker
docker ps
docker info
~~~

Question: is the container engine available?

### Layer 3: k3d

~~~bash
k3d cluster list
k3d node list
docker ps
~~~

Question: do the expected K3s containers exist and run?

### Layer 4: kubectl connection

~~~bash
kubectl config current-context
kubectl cluster-info
kubectl get nodes
~~~

Question: does kubectl have the correct kubeconfig and API endpoint?

### Layer 5: Kubernetes objects

~~~bash
kubectl get pods -A
kubectl get events -A --sort-by=.lastTimestamp
kubectl describe pod <pod-name> -n <namespace>
kubectl logs <pod-name> -n <namespace>
~~~

Question: did Kubernetes schedule and start the workload?

### Layer 6: Argo CD and GitOps

~~~bash
kubectl get applications -n argocd
kubectl describe application <app-name> -n argocd
argocd app get <app-name>
git status
git log --oneline -5
~~~

Question: is Argo CD watching the repository, path, and revision I think it is?

| Symptom | First command | Likely layer |
|---|---|---|
| kubectl tries 'localhost:8080' | 'kubectl config current-context' | kubeconfig |
| Docker daemon unavailable | 'sudo systemctl status docker' | Docker |
| k3d cluster absent | 'k3d cluster list' | k3d |
| node 'NotReady' | 'kubectl describe node <node-name>' | Kubernetes node |
| pod 'Pending' | 'kubectl describe pod <pod-name> -n <namespace>' | scheduling/resources |
| pod 'ImagePullBackOff' | 'kubectl describe pod <pod-name> -n <namespace>' | image name/registry |
| pod 'CrashLoopBackOff' | 'kubectl logs <pod-name> -n <namespace>' | application |
| Service has no endpoints | 'kubectl get endpointslice -n <namespace>' | labels/readiness |
| Argo CD 'OutOfSync' | 'argocd app get <app-name>' | Git/live difference |
| Argo CD cannot sync | 'kubectl describe application <app-name> -n argocd' | repository/path/manifest |

---

## 12. Ten-minute retrieval drill

Do not look at the answers first.

1. What is the difference between a VM, a Docker container, and a Kubernetes Pod?
2. Which command proves that k3d created the cluster?
3. Which command proves kubectl is connected to the intended cluster?
4. What does '-A' mean in kubectl?
5. Why can a completed 'hello-world' container disappear from 'docker ps'?
6. Why are 'argocd' and 'dev' separate namespaces?
7. What does 'Synced' mean, and why is it not the same as 'Healthy'?
8. What is the desired-state path from a Git image change to a new Pod?
9. Why should the v1 to v2 test change Git rather than use 'kubectl set image'?
10. If a Service has no endpoints, which relationship should you inspect first?

### Answer key

1. A VM is a virtual machine; a Docker container is an isolated process managed by Docker; a Pod is Kubernetes' smallest deployable workload unit and may contain one or more containers.
2. 'k3d cluster list'.
3. 'kubectl config current-context' identifies the selected profile; 'kubectl cluster-info' and 'kubectl get nodes' test API access.
4. All namespaces.
5. The process exits, so the container stops; 'docker ps' shows only running containers while 'docker ps -a' also shows stopped ones.
6. Argo CD is the controller; 'dev' is where the managed application runs.
7. 'Synced' describes agreement with Git; 'Healthy' describes runtime condition.
8. Git manifest → Argo CD detects/reconciles → Kubernetes Deployment changes → ReplicaSet rolls out → Pods use the new image.
9. Direct kubectl changes bypass the GitOps source of truth and hide reconciliation.
10. Check Service selectors, Pod labels, readiness, and EndpointSlices.

---

## 13. Compact command block to memorize

Use this only after understanding each command:

~~~bash
hostname
docker ps
k3d cluster list
kubectl config current-context
kubectl get nodes -o wide
kubectl get pods -A

kubectl get namespaces
kubectl get pods -n argocd
kubectl get applications -n argocd
kubectl get pods -n dev
kubectl get services -n dev
kubectl get endpointslice -n dev

git status
git log --oneline -5
argocd app list
argocd app get <app-name>
~~~

The goal is not to memorize output. Explain what exists, where it exists, who owns it, what desired state it represents, whether it is healthy, and what layer you would inspect next.

---

## 14. Official references

- Kubernetes kubectl command reference: https://kubernetes.io/docs/reference/kubectl/
- Kubernetes namespaces: https://kubernetes.io/docs/concepts/overview/working-with-objects/namespaces/
- Kubernetes debugging guide: https://kubernetes.io/docs/tasks/debug/debug-application/
- k3d documentation: https://k3d.io/
- Argo CD getting started: https://argo-cd.readthedocs.io/en/stable/getting_started/
- Argo CD Application specification: https://argo-cd.readthedocs.io/en/stable/user-guide/application-specification/
- Argo CD automated sync: https://argo-cd.readthedocs.io/en/stable/user-guide/auto_sync/

