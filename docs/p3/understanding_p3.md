# Understanding Part 3: K3d, Docker, and Argo CD

Part 3 changes both the infrastructure and the deployment philosophy:

~~~text
p1: Vagrant → K3s server + K3s agent
p2: Vagrant → K3s server → apps, Services, Ingress
p3: VM → Docker → k3d → K3s containers → Argo CD → GitHub manifests
~~~

The final demonstration is: run an application as `v1`, change the desired
image version to `v2` in a public GitHub repository, and prove that Argo
CD updates the running application.

This guide establishes the concepts first. It does not install software,
create a VM, create a cluster, or push to GitHub.

---

## 1. Exact subject requirements

You must:

- work on a virtual machine;
- install Docker, K3d, kubectl, and required tools with an explainable script;
- create a K3d cluster;
- create namespaces `argocd` and `dev`;
- install Argo CD in `argocd`;
- deploy one application into `dev` from a public GitHub repository;
- provide two visibly different application versions tagged exactly `v1` and `v2`;
- change the desired version in Git and verify that the running app changed.

You may use Wil's public `wil42/playground` image, which listens on port
`8888`, or build an application and publish a public Docker Hub image with
tags `v1` and `v2`. If you build your own, the versions must have visible
differences.

The GitHub repository name must contain the login of a group member. The
subject is the authority for the required p3 demonstration:
[Part 3 in the subject PDF](../../en.subject.pdf).

---

## 2. The central problem: who is the source of truth?

In p2 you operated the cluster directly:

~~~text
edit local YAML → kubectl apply → live cluster changes
~~~

That is manual deployment. The live cluster can drift away from the files.

In p3, Git becomes the declared source of truth:

~~~text
edit manifest → commit → push
        ↓
Argo CD fetches Git and compares it with the cluster
        ↓
Argo CD synchronizes Kubernetes objects
        ↓
Kubernetes controllers create/update Pods
~~~

This is GitOps: desired state is versioned in Git and a controller inside the
cluster continuously works to make live state match it.

The subject calls this continuous integration, but Argo CD is primarily doing
continuous delivery/deployment. GitHub stores desired configuration; Argo CD
deploys it; Kubernetes runs it.

Reference: [Argo CD GitOps automation](https://argo-cd.readthedocs.io/en/stable/user-guide/ci_automation/).

---

## 3. K3s versus k3d

### K3s

K3s is a lightweight, fully compliant Kubernetes distribution. In p1 and p2,
it ran directly inside Ubuntu as a server or agent service.

~~~text
Ubuntu VM
└── K3s
    ├── Kubernetes API server
    ├── controllers and scheduler
    ├── datastore
    ├── container runtime
    └── application Pods
~~~

### k3d

k3d is a wrapper that creates and manages K3s nodes as Docker containers. It
is not another Kubernetes distribution and it does not replace Docker.

~~~text
Ubuntu VM
└── Docker daemon
    └── k3d-managed containers
        ├── K3s server node
        ├── optional K3s agent nodes
        └── load balancer
~~~

Defense answer:

> K3s is the Kubernetes distribution. K3d is a tool that runs K3s clusters
> in Docker and manages their lifecycle.

Official references: [K3s in Docker](https://docs.k3s.io/advanced#running-k3s-in-docker)
and the [k3d overview](https://k3d.io/stable/).

The reason p3 uses k3d is convenience: Docker containers make a local K3s
cluster fast to create and destroy. The nodes are containers, not VirtualBox
VMs.

---

## 4. The tools and their boundaries

| Tool | Responsibility |
| --- | --- |
| Docker | Runs containers on the VM (created by hand, p3 does not use Vagrant) |
| K3s | Provides Kubernetes inside the k3d nodes |
| k3d | Creates and manages K3s-in-Docker clusters |
| kubectl | Client for the selected Kubernetes API |
| GitHub | Stores desired Kubernetes manifests |
| Argo CD | Reads Git and synchronizes Kubernetes resources |
| Docker Hub | Stores public application images and tags |

The two important registry flows are different:

~~~text
GitHub YAML ──> Argo CD ──> Kubernetes API
Docker Hub image ──> K3s runtime ──> application Pod
~~~

GitHub does not directly run the image. Argo CD reads the manifest, and the
K3s runtime pulls the image named in that manifest.

---

## 5. Context and namespaces

`kubectl` talks to the cluster selected by its kubeconfig current context.
P1/p2 contexts and the p3 k3d context are separate.

~~~bash
kubectl config get-contexts
kubectl config current-context
kubectl cluster-info
kubectl get nodes -o wide
~~~

Always identify the context before trusting a successful command.

A namespace is a logical scope for Kubernetes resources, not a separate
cluster:

~~~text
argocd
├── Argo CD components
└── Application object

dev
├── application Deployment
├── application Service
└── application Pod(s)
~~~

The `Application` object normally lives in `argocd`, while its
`destination.namespace` is `dev`:

~~~text
Application object in argocd → manages resources in dev
~~~

This separation is an explicit subject requirement.

---

## 6. Docker images, containers, and tags

- An **image** is a packaged application/filesystem template.
- A **container** is a running instance of an image.
- A **registry** stores images.
- A **tag** names a version, such as `wil42/playground:v1`.

The Deployment connects Git to the image registry:

~~~yaml
image: wil42/playground:v1
~~~

Changing the reference to `v2` changes the Pod template. Kubernetes then
rolls out a new version. Argo CD's job is to make the Git change appear in
Kubernetes.

Explicit `v1` and `v2` tags make the evaluation observable. `latest` is
less useful because registry contents can change while the manifest does not.

Wil's application listens on `8888`, so a matching Service could use:

~~~yaml
ports:
  - port: 8888
    targetPort: 8888
~~~

`port` is the Service-side port; `targetPort` is the application-side
port—the same distinction learned in p2.

---

## 7. Argo CD and the Application resource

Argo CD is itself a Kubernetes application installed in `argocd`. The
important components are:

| Component | Job |
| --- | --- |
| API server | UI/API access |
| Repo server | Fetches and prepares repository manifests |
| Application controller | Compares Git and live state, then syncs |
| Redis | Caches Argo CD data |

The **application controller** is the key GitOps component. It watches
`Application` objects, reads the configured repository, compares desired
resources with live resources, and synchronizes according to policy.

An `Application` is an Argo CD custom resource. Conceptually:

~~~yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: playground
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/flutterde/iot-ochouati.git
    targetRevision: main
    path: app
  destination:
    server: https://kubernetes.default.svc
    namespace: dev
  syncPolicy:
    automated: {}
~~~

Read this as five questions:

1. What is being defined? An Argo CD `Application`.
2. Where does it live? Namespace `argocd`.
3. Where are the manifests? Repository URL, revision, and path.
4. Where are they deployed? The in-cluster API server and namespace `dev`.
5. Is deployment manual or automatic? The sync policy answers that.

`https://kubernetes.default.svc` is the Kubernetes API Service reachable
from inside the same cluster. Argo CD therefore does not need a second
external cluster for this exercise.

Reference: [Argo CD Application specification](https://argo-cd.readthedocs.io/en/latest/user-guide/application-specification/).

---

## 8. Synced versus Healthy

These statuses answer different questions:

~~~text
Synced?  Does live configuration match Git?
Healthy? Is the running application functioning?
~~~

Examples:

- A bad image can be `Synced` because Git really declares that bad image,
  while its Pod is unhealthy.
- A manually modified but working Deployment can be `Healthy` while
  `OutOfSync` with Git.

Automated sync follows this sequence:

~~~text
push Git change → Argo CD detects OutOfSync → sync → Kubernetes rollout
~~~

`prune` allows Argo CD to delete resources removed from Git. `selfHeal`
allows it to repair some live changes made outside Git. Understand these
before enabling them. See [automated sync](https://argo-cd.readthedocs.io/en/stable/user-guide/auto_sync/).

---

## 9. The required v1 to v2 proof

Initial Git state:

~~~yaml
image: wil42/playground:v1
~~~

Argo CD syncs it into `dev`; the response identifies v1.

Then change the manifest in Git to:

~~~yaml
image: wil42/playground:v2
~~~

Commit and push. Do not use `kubectl set image` for the evaluation
demonstration: that changes live state without changing Git and bypasses the
GitOps source-of-truth proof.

Show evidence at four levels:

~~~bash
# Git
grep 'image:' deployment.yaml

# Argo CD
argocd app get <application-name>

# Kubernetes
kubectl get deployment,pods -n dev

# Application response; exact access method depends on your Service
curl http://localhost:8888/
~~~

The proof is:

~~~text
Git says v2 → Argo CD Synced → Pod runs v2 → response says v2
~~~

---

## 10. Two repositories, two responsibilities

There can be two public repositories:

1. **GitHub configuration repository:** Kubernetes manifests watched by
   Argo CD. This is mandatory.
2. **Docker Hub image repository:** image tags `v1` and `v2` if you build
   your own application instead of using Wil's image.

~~~text
GitHub repo     → YAML desired state → Argo CD
Docker Hub repo → application image  → K3s runtime
~~~

Never commit kubeconfigs, private keys, tokens, passwords, Docker
credentials, or other secrets to the public configuration repository.

---

## 11. Nested reconciliation: the p3 upgrade

The p2 Deployment already used a reconciliation loop:

~~~text
Deployment desired replicas → ReplicaSet → Pods
~~~

P3 adds another controller and another desired-state boundary:

~~~text
Git desired state
      ↓ Argo CD controller
Kubernetes object desired state
      ↓ Deployment controller
ReplicaSet and Pod live state
~~~

This is the deepest p3 idea: Argo CD reconciles the cluster against Git,
while Kubernetes reconciles workloads against Kubernetes objects.

---

## 12. Commands to recognize later

Learn which layer each command observes:

~~~bash
# Docker
docker ps
docker images
docker network ls

# k3d
k3d cluster list
k3d node list

# Kubernetes
kubectl get nodes
kubectl get ns
kubectl get pods -A

# Argo CD
kubectl get pods -n argocd
kubectl get applications -n argocd
argocd app list
argocd app get <application-name>
~~~

For relationship debugging:

~~~bash
kubectl get application <application-name> -n argocd -o yaml
kubectl get deployment,pod -n dev -o wide
kubectl describe application <application-name> -n argocd
~~~

Do not run commands blindly. First predict which layer can know the answer.

---

## 13. Deliberate experiments

Perform these after the basic setup works. Predict, observe, then explain.

### A. Wrong kubeconfig context

Switch away from the p3 context and run `kubectl get nodes`. Identify
which output proves that another cluster answered. Switch back and explain
why context is part of a command's meaning.

### B. Manual drift

After a successful sync, make a small live change with `kubectl`, such as
scaling the Deployment. Observe whether Argo CD reports `OutOfSync` and
whether your selected self-healing policy repairs it.

### C. Uncommitted Git change

Change v1 to v2 locally but do not push. Predict whether the cluster changes.
Then push and observe the difference. Argo CD watches the repository, not
your uncommitted working tree.

### D. Wrong repository path

Point the Application at a directory with no valid manifests. Inspect Argo
CD's error condition. This separates repository/path problems from runtime
problems.

### E. Nonexistent image tag

Change Git to a nonexistent image tag. Argo CD may successfully sync the
bad declaration while Kubernetes reports an image-pull failure. This is why
`Synced` and `Healthy` are separate signals.

---

## 14. Defense questions

1. What is K3s, and what is k3d?
2. Why does k3d need Docker?
3. Are k3d nodes VMs or containers?
4. What does the current kubectl context control?
5. Why are `argocd` and `dev` separate?
6. Where does the Application object live?
7. Where do its application resources live?
8. What do `repoURL`, `path`, and `targetRevision` identify?
9. What is the difference between `Synced` and `Healthy`?
10. What happens after changing v1 to v2 in Git?
11. Why should the evaluation not use `kubectl set image`?
12. Which controller reconciles Git state, and which reconciles Pods?

Short answer key: K3s is Kubernetes; k3d runs K3s in Docker; Docker hosts
the nodes; context selects the API server; Argo CD lives in `argocd` and
deploys to `dev`; source fields locate Git manifests; Synced means config
matches while Healthy means runtime works; Git v1→v2 triggers Argo CD and
then a Kubernetes rollout; Argo CD's application controller reconciles Git
and Deployment/ReplicaSet controllers reconcile Pods.

---

## 15. Learning sequence before building

1. Recall p1/p2: context, namespace, Deployment, Service, and reconciliation.
2. Practice Docker: image, container, registry, tag, port, and logs.
3. Practice k3d: create/list/delete a disposable cluster and identify Docker
   containers and the kubectl context.
4. Practice namespaces: create `argocd` and `dev`; explain ownership.
5. Practice Argo CD: install it and inspect its components.
6. Practice manual sync from a public repository.
7. Practice automated sync after a Git change.
8. Perform the v1 → v2 proof.
9. Break the setup with a wrong path, image, and manual drift; diagnose each
   from evidence.

The key mental model is:

~~~text
Git desired state
    ↓ Argo CD controller
Kubernetes object desired state
    ↓ Deployment controller
ReplicaSet and Pod live state
~~~

---

## References

- [Subject PDF, Part 3](../../en.subject.pdf)
- [K3s documentation](https://docs.k3s.io/)
- [K3s running in Docker](https://docs.k3s.io/advanced#running-k3s-in-docker)
- [k3d documentation](https://k3d.io/stable/)
- [Argo CD getting started](https://argo-cd.readthedocs.io/en/latest/getting_started/)
- [Argo CD Application specification](https://argo-cd.readthedocs.io/en/latest/user-guide/application-specification/)
- [Argo CD automated sync](https://argo-cd.readthedocs.io/en/stable/user-guide/auto_sync/)
