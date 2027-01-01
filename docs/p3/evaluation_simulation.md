# P3 Evaluation Simulation

This document simulates a real evaluation. Imagine several students and evaluators are around you asking questions at the same time.

The objective is not to recite commands. The objective is to prove that you understand:

- the infrastructure layers;
- the difference between K3s and k3d;
- how Argo CD is installed;
- how a private Git repository is authenticated;
- how an Application object connects Git to Kubernetes;
- why Argo CD and the application use different namespaces;
- how v1 becomes v2;
- how to diagnose failures from evidence.

---

## 1. The thirty-second project explanation

If the evaluator says, "Explain your P3 in a few sentences", answer:

> P3 runs on one Ubuntu virtual machine. Docker runs k3d, and k3d runs a K3s Kubernetes node as a Docker container. I installed Argo CD in the argocd namespace and created a dev namespace for the application. Argo CD reads the Kubernetes manifests from my GitHub repository and automatically reconciles them into the dev namespace. The application starts with the Wil playground image tagged v1. When I change the Git manifest to v2 and push it, Argo CD detects the difference and Kubernetes rolls out a new Pod using v2.

Then draw this:

~~~text
Ubuntu VM
  ↓
Docker daemon
  ↓
k3d-managed K3s containers
  ↓
Kubernetes API
  ↓
Argo CD in argocd
  ↓ reads
GitHub manifests
  ↓ applies
Application resources in dev
  ↓
Deployment → ReplicaSet → Pod → Container
~~~

This explanation proves that you understand the complete path instead of only knowing isolated commands.

---

## 2. The five layers you must separate

### Layer 1: Virtual machine

The VM provides the Linux environment where the P3 tools run.

Useful evidence:

~~~bash
hostname
cat /etc/os-release
ip a
~~~

### Layer 2: Docker

Docker provides the container engine used by k3d.

Useful evidence:

~~~bash
docker --version
docker ps
docker info
~~~

### Layer 3: k3d and K3s

k3d creates and manages K3s nodes as Docker containers.

Useful evidence:

~~~bash
k3d version
k3d cluster list
k3d node list
~~~

### Layer 4: Kubernetes

Kubernetes schedules and reconciles workloads.

Useful evidence:

~~~bash
kubectl config current-context
kubectl get nodes
kubectl get pods -A
~~~

### Layer 5: Argo CD and GitOps

Argo CD compares Git desired state with Kubernetes live state.

Useful evidence:

~~~bash
kubectl get applications -n argocd
kubectl get application playground -n argocd
git log --oneline -5
~~~

Defense rule:

> When something fails, identify the lowest failing layer first. Do not begin with Argo CD if Docker or the Kubernetes API is already unavailable.

---

## 3. Opening the evaluation: baseline checks

Run these in order:

~~~bash
hostname
docker ps
k3d cluster list
kubectl config current-context
kubectl get nodes -o wide
kubectl get namespaces
kubectl get pods -A
~~~

Expected interpretation:

| Evidence | Meaning |
|---|---|
| k3d containers are running | Docker and k3d are functioning |
| context is k3d-iot-p3 | kubectl is pointed at the P3 cluster |
| node is Ready | Kubernetes can schedule workloads |
| argocd exists | Argo CD namespace was created |
| dev exists | application destination namespace was created |
| Argo CD Pods are Running | Argo CD control plane is available |

Do not say only, "Everything is running." Say what each result proves.

---

## 4. Question: What is the difference between K3s and k3d?

Strong answer:

> K3s is a lightweight, fully compliant Kubernetes distribution. It provides the Kubernetes server, controllers, scheduler, API server, datastore, and container runtime. k3d is a separate management tool that runs K3s nodes inside Docker containers. k3d does not replace Kubernetes; it makes a local K3s cluster easy to create and delete.

Diagram:

~~~text
K3s = Kubernetes distribution

k3d = tool that runs K3s in Docker

Ubuntu VM
  └── Docker
        └── k3d
              └── K3s server container
~~~

Follow-up question: "Why did you use k3d in P3?"

Answer:

> It gives me a disposable local Kubernetes cluster. I can create or delete the cluster quickly while keeping the VM and project files. The trade-off is that the Kubernetes node is a Docker container instead of a separate VM or a native host service.

---

## 5. Question: Why is kubectl context not a namespace?

Strong answer:

> A kubectl context is a client-side connection profile. It selects a cluster, credentials, and optionally a default namespace. k3d-iot-p3 is the name of the context. A namespace is a resource inside the selected Kubernetes cluster, such as argocd or dev.

Diagram:

~~~text
kubectl context: k3d-iot-p3
  ├── cluster endpoint
  ├── credentials
  └── optional default namespace

Kubernetes namespaces inside that cluster:
  ├── default
  ├── kube-system
  ├── argocd
  └── dev
~~~

Commands:

~~~bash
kubectl config current-context
kubectl config get-contexts
kubectl get namespaces
kubectl config view --minify
~~~

If the context is missing, kubectl may try localhost:8080. That is a kubeconfig connection problem, not an application problem.

---

## 6. Question: Why are argocd and dev separate?

Strong answer:

> argocd contains the Argo CD control plane and its configuration. dev contains the application that Argo CD manages. Separating them makes ownership clear: Argo CD is the controller, while dev is the workload destination.

Diagram:

~~~text
argocd
  ├── Argo CD server
  ├── repository server
  ├── application controller
  ├── Redis
  └── Application object

dev
  ├── playground Deployment
  ├── ReplicaSet
  ├── Pod
  └── Service
~~~

Important nuance:

> The Application object itself lives in argocd, but its destination namespace is dev.

---

## 7. Question: What did installing Argo CD create?

Strong answer:

> The installation applied official Kubernetes manifests. They created Argo CD Pods, Deployments, possibly StatefulSets, Services, ServiceAccounts, Secrets, permissions, and CustomResourceDefinitions. The CRDs extend the Kubernetes API so Kubernetes can understand Argo CD resources such as Application.

Evidence:

~~~bash
kubectl get pods -n argocd
kubectl get deployments -n argocd
kubectl get statefulsets -n argocd
kubectl get services -n argocd
kubectl get crd | grep argoproj
~~~

Do not confuse:

- a Deployment with a Pod;
- a Service with a process;
- a CRD with one custom resource;
- a ClusterRole with a workload.

---

## 8. Question: What is a CRD?

Strong answer:

> A CustomResourceDefinition extends the Kubernetes API. It teaches Kubernetes a new resource type. Argo CD installs a CRD called applications.argoproj.io, which allows Kubernetes to store and validate Application objects.

Analogy:

~~~text
CRD = definition of a new resource type
Application = one object created from that type
~~~

Evidence:

~~~bash
kubectl get crd applications.argoproj.io
kubectl describe crd applications.argoproj.io
kubectl get applications -n argocd
~~~

Follow-up: "Is a CRD namespaced?"

Answer:

> The Application resource is namespaced, but the CRD that defines the Application type is cluster-scoped. That is why a namespace flag does not place the CRD into argocd.

---

## 9. Question: What is the Argo CD Application object?

Strong answer:

> It is an Argo CD custom resource. It declares which Git repository and path contain the desired Kubernetes manifests, which revision to use, which cluster to deploy to, which namespace to target, and whether synchronization is manual or automatic.

The current Application has this logical structure:

~~~text
Application playground
  lives in: argocd
  repository: https://github.com/flutterde/iot-ochouati.git
  revision: main
  path: app
  destination: in-cluster Kubernetes API
  namespace: dev
  sync: automated
~~~

The app manifests live in their own repository, iot-ochouati. amejdoub holds the scripts and the Application file, and pushing to amejdoub deploys nothing.

Inspect it:

~~~bash
kubectl get application playground -n argocd -o yaml
kubectl describe application playground -n argocd
~~~

---

## 10. Question: Why does a private repository need a Secret?

Our final setup does not use one: the repository is public and the URL is HTTPS. This is the answer if an evaluator asks about private repositories.

Strong answer:

> Argo CD runs inside the Kubernetes cluster. It cannot automatically use the SSH key from my host or VM login. I generated a dedicated read-only SSH key, added the public key as a GitHub deploy key, and stored the private key in an Argo CD repository Secret in the argocd namespace.

The authentication path is:

~~~text
Argo CD repository server
  ↓ reads private key from
Kubernetes Secret in argocd
  ↓ authenticates with
GitHub deploy key
  ↓ reads
private repository
~~~

Evidence without exposing the key:

~~~bash
kubectl describe secret <repo-secret> -n argocd
~~~

Never run this during a public demonstration:

~~~bash
kubectl get secret <repo-secret> -n argocd -o yaml
~~~

That prints encoded secret data. Base64 is encoding, not encryption.

---

## 11. Question: Why is the deploy key read-only?

Strong answer:

> Argo CD only needs to read manifests from Git. It does not need permission to push commits. A read-only deploy key follows least privilege: if the credential is compromised, it cannot modify the repository.

The private key should not be:

- committed to Git;
- placed in a YAML file in the repository;
- pasted into a public chat;
- reused for personal SSH access;
- given write access when read access is sufficient.

---

## 12. Question: What does Synced mean?

Strong answer:

> Synced means the live Kubernetes objects match the desired manifests from the configured Git revision and path. It does not necessarily mean the application is functioning correctly.

Two statuses answer different questions:

~~~text
Synced  = Does live configuration match Git?
Healthy = Is the running resource functioning?
~~~

Examples:

- a wrong image can be Synced but Degraded;
- a manually changed working Deployment can be Healthy but OutOfSync.

Inspect both:

~~~bash
kubectl get application playground -n argocd
argocd app get playground
~~~

The CLI is optional; the Kubernetes Application status is authoritative evidence too.

---

## 13. Question: Why was the first health status Progressing?

Strong answer:

> Argo CD completed the sync quickly, but Kubernetes still needed to create the ReplicaSet, pull the image, start the container, and report readiness. Progressing is a temporary rollout state. Once the Pod is Ready and the Deployment is Available, the Application should become Healthy.

Evidence:

~~~bash
kubectl get deployment playground -n dev
kubectl get pods -n dev
kubectl rollout status deployment/playground -n dev
kubectl get application playground -n argocd
~~~

A real failure would be supported by evidence such as:

- CrashLoopBackOff;
- ImagePullBackOff;
- Pending;
- failed events;
- repeated container restarts.

---

## 14. Question: Explain the complete reconciliation chain

Strong answer:

> Git is the source of truth. Argo CD reads the Application object and fetches the configured path from Git. It compares those manifests with live Kubernetes objects. If there is a difference, it applies the desired objects. Kubernetes then runs its own controllers: the Deployment creates or updates a ReplicaSet, and the ReplicaSet creates or replaces Pods.

Diagram:

~~~text
Git manifest
  ↓
Argo CD Application controller
  ↓
Kubernetes Deployment
  ↓
ReplicaSet
  ↓
Pod
  ↓
Container
~~~

This is nested reconciliation:

~~~text
Argo CD reconciles Git against Kubernetes.
Kubernetes reconciles Deployments against Pods.
~~~

---

## 15. Question: Explain the Deployment manifest

The essential Deployment fields are:

~~~yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: playground
spec:
  replicas: 1
  selector:
    matchLabels:
      app: playground
  template:
    metadata:
      labels:
        app: playground
    spec:
      containers:
        - name: playground
          image: wil42/playground:v1
          ports:
            - containerPort: 8888
~~~

Strong explanation:

- Deployment declares the desired application workload.
- replicas declares one desired Pod.
- selector tells the Deployment which Pods belong to it.
- template defines the Pod that should be created.
- labels identify the Pod.
- image identifies the container version.
- containerPort documents the port used by the container.

The Deployment selector must match the labels in the Pod template. Otherwise the controller cannot correctly manage its Pods.

---

## 16. Question: Explain the Service manifest

The essential Service fields are:

~~~yaml
apiVersion: v1
kind: Service
metadata:
  name: playground
spec:
  selector:
    app: playground
  ports:
    - port: 8888
      targetPort: 8888
  type: LoadBalancer
~~~

Strong explanation:

- the Service selects Pods labeled app: playground;
- port 8888 is the Service port;
- targetPort 8888 is the application container port;
- LoadBalancer makes K3s publish the port on the node, and k3d maps port 8888 of the VM to it;
- EndpointSlices contain the ready Pod addresses selected by the Service.

The traffic path is:

~~~text
curl localhost:8888 → k3d load balancer → Service port 8888 → targetPort 8888 → Pod
~~~

Inspect it:

~~~bash
kubectl get service playground -n dev
kubectl get endpointslice -n dev \
  -l kubernetes.io/service-name=playground -o wide
~~~

If the EndpointSlice has no addresses, investigate selectors, labels, readiness, and Pod status.

---

## 17. Live demonstration: prove v1 is running

Use four evidence levels.

### Level 1: Git

Run this from the iot-ochouati folder:

~~~bash
git show main:app/deployment.yaml | grep image
~~~

Expected:

~~~text
image: wil42/playground:v1
~~~

### Level 2: Argo CD

~~~bash
kubectl get application playground -n argocd
kubectl describe application playground -n argocd
~~~

Expected:

~~~text
Synced
Healthy
~~~

### Level 3: Kubernetes

~~~bash
kubectl get deployment,pods -n dev -o wide
kubectl get pods -n dev -o jsonpath='{range .items[*]}{.metadata.name}{" -> "}{.spec.containers[*].image}{"\n"}{end}'
~~~

Expected: a Pod using wil42/playground:v1.

### Level 4: Application response

~~~bash
curl http://localhost:8888/
~~~

No port-forward is needed, so the same command keeps working after the rollout.

The response is the final proof that the running application is reachable.

---

## 18. Live demonstration: change v1 to v2

First explain the experiment:

> I will change only the image tag in Git. I will not use kubectl set image because that would change the live cluster directly and bypass the GitOps source of truth.

In the iot-ochouati repository (not amejdoub), edit:

~~~text
app/deployment.yaml
~~~

Change only:

~~~yaml
image: wil42/playground:v1
~~~

to:

~~~yaml
image: wil42/playground:v2
~~~

Review the change, from the iot-ochouati folder:

~~~bash
git diff -- app/deployment.yaml
~~~

The diff should show only the tag change.

Commit and push:

~~~bash
git add app/deployment.yaml
git commit -m "Update playground to v2"
git push origin main
~~~

Watch Argo CD:

~~~bash
kubectl get application playground -n argocd
kubectl describe application playground -n argocd
~~~

Watch the rollout:

~~~bash
kubectl rollout status deployment/playground -n dev
kubectl get pods -n dev -o wide
~~~

Prove the image changed:

~~~bash
kubectl get pods -n dev -o jsonpath='{range .items[*]}{.metadata.name}{" -> "}{.spec.containers[*].image}{"\n"}{end}'
~~~

Test the response again:

~~~bash
curl http://localhost:8888/
~~~

The final proof is:

~~~text
Git says v2
  ↓
Argo CD detects OutOfSync
  ↓
Argo CD synchronizes
  ↓
Deployment template changes
  ↓
New ReplicaSet and Pod
  ↓
Pod runs v2
  ↓
Application response shows v2
~~~

---

## 19. Question: Why not use kubectl set image?

Strong answer:

> kubectl set image changes the live Deployment directly. It does not update Git. That creates drift: the live cluster may run v2 while Git still declares v1. Argo CD will eventually detect the difference and may restore v1, depending on synchronization settings. For the evaluation, the change must originate in Git.

Direct mutation:

~~~text
kubectl set image → live cluster only
~~~

GitOps mutation:

~~~text
edit Git → commit → push → Argo CD → live cluster
~~~

---

## 20. Question: What happens when a Pod is deleted?

Strong answer:

> The Deployment does not disappear. The ReplicaSet observes that the number of actual Pods is lower than the desired replica count and creates a replacement. The replacement receives a new Pod name and usually a new Pod IP. The Service continues to provide a stable endpoint because it selects the new Pod through labels and updates its EndpointSlice.

Test:

~~~bash
kubectl delete pod -n dev -l app=playground
kubectl get pods -n dev -w
~~~

In another terminal:

~~~bash
kubectl get endpointslice -n dev \
  -l kubernetes.io/service-name=playground -o wide
~~~

Important:

- Pod identity is temporary.
- Deployment identity is stable.
- Service identity is stable.
- EndpointSlice membership changes as Pods become ready or disappear.

---

## 21. Question: What if I change Git but do not push?

Strong answer:

> Argo CD cannot see an unpushed local change because it watches the configured remote repository and revision. The local file changes, but the cluster should not change. This is an important proof that Git is the source of truth.

Experiment, from the iot-ochouati folder:

~~~bash
git diff -- app/deployment.yaml
kubectl get application playground -n argocd
kubectl get pods -n dev
~~~

Then restore or commit the file. Never leave the repository in an accidental state before the evaluation.

---

## 22. Failure simulation: wrong Git path

If the Application points to a nonexistent path:

~~~text
wrong-path
~~~

Argo CD cannot render the desired manifests.

Expected investigation:

~~~bash
kubectl get application playground -n argocd
kubectl describe application playground -n argocd
kubectl logs -n argocd deployment/argocd-repo-server
~~~

Explain:

> The Kubernetes cluster may be healthy while Argo CD cannot synchronize because the Git source definition is wrong. This is a source/repository layer problem, not a Pod scheduling problem.

---

## 23. Failure simulation: wrong image

If Git declares an image that does not exist:

~~~yaml
image: wil42/playground:does-not-exist
~~~

Argo CD may report Synced because the live manifest matches Git, but the Pod may become ImagePullBackOff.

Investigate:

~~~bash
kubectl get application playground -n argocd
kubectl get pods -n dev
kubectl describe pod <pod-name> -n dev
kubectl get events -n dev --sort-by=.lastTimestamp
~~~

Explain:

> Synced means the configuration agrees with Git. It does not certify that the image exists or that the application is healthy.

Restore the valid image after the experiment.

---

## 24. Failure simulation: selector mismatch

If the Service selector is:

~~~yaml
selector:
  app: wrong-label
~~~

but the Pod label is:

~~~yaml
labels:
  app: playground
~~~

then the Service has no matching endpoints.

Investigate:

~~~bash
kubectl get service playground -n dev -o yaml
kubectl get pods -n dev --show-labels
kubectl get endpointslice -n dev \
  -l kubernetes.io/service-name=playground -o wide
~~~

Explain:

> The Service exists, but its selector does not match the Pod labels. Therefore the Service has no backend endpoints and cannot forward traffic.

---

## 25. Failure simulation: private repository authentication

If the repository Secret is missing or wrong:

~~~bash
kubectl get secret <repo-secret> -n argocd
kubectl get application playground -n argocd
kubectl describe application playground -n argocd
kubectl logs -n argocd deployment/argocd-repo-server
~~~

Typical symptoms include:

- repository authentication failure;
- permission denied;
- host key verification error;
- unable to fetch revision;
- Application status Unknown or OutOfSync.

Explain the authentication chain:

~~~text
repository URL in Application
  ↓
repository Secret selected by URL
  ↓
SSH private key
  ↓
GitHub deploy key
  ↓
private repository
~~~

Do not solve an authentication problem by making the deploy key writable. Fix the URL, key, Secret, or host-key configuration.

---

## 26. Defense question: Why use an HTTPS URL?

Strong answer:

> The repository is public, so Argo CD can read it over HTTPS without any credentials. An SSH URL would need a private key even for a public repository.

---

## 27. Defense question: Why must the repository be public?

Strong answer:

> The subject requires a public GitHub repository with the login of a group member in its name. It also means Argo CD needs no Secret or deploy key to read it.

If the repository is private, the Application stays Unknown with "authentication required: Repository not found".

---

## 28. Defense question: What is the role of the Git branch?

Strong answer:

> The Application uses targetRevision main, so Argo CD reads the main branch. A commit pushed to another branch will not affect this Application unless the target revision is changed.

Evidence, from the iot-ochouati folder:

~~~bash
git branch --show-current
git log --oneline --decorate -5
kubectl get application playground -n argocd -o yaml
~~~

The three source coordinates must agree:

~~~text
repository URL
branch or revision
path inside the repository
~~~

---

## 29. Defense question: What does an automated sync policy do?

Strong answer:

> The automated policy allows Argo CD to synchronize the Application after it detects a difference between Git and the cluster. Without automated sync, Argo CD can report OutOfSync and wait for a manual sync.

Current policy:

~~~yaml
syncPolicy:
  automated: {}
~~~

More aggressive options exist:

~~~yaml
syncPolicy:
  automated:
    prune: true
    selfHeal: true
~~~

- prune allows deletion of resources removed from Git;
- selfHeal lets Argo CD repair some live changes made outside Git.

Understand these options before enabling them.

---

## 30. Complete command sequence for the evaluator

Run only commands that help prove a statement.

### Infrastructure

~~~bash
hostname
docker ps
k3d cluster list
k3d node list
~~~

### Kubernetes connection

~~~bash
kubectl config current-context
kubectl get nodes -o wide
kubectl get namespaces
~~~

### Argo CD control plane

~~~bash
kubectl get pods -n argocd
kubectl get services -n argocd
kubectl get crd applications.argoproj.io
~~~

### Argo CD Application

~~~bash
kubectl get application playground -n argocd
kubectl describe application playground -n argocd
~~~

### Managed application

~~~bash
kubectl get deployment,replicaset,pods,service -n dev -o wide
kubectl get endpointslice -n dev \
  -l kubernetes.io/service-name=playground -o wide
~~~

### GitOps proof

Run the git commands from the iot-ochouati folder:

~~~bash
git log --oneline -5
git show main:app/deployment.yaml | grep image
kubectl get pods -n dev -o jsonpath='{range .items[*]}{.metadata.name}{" -> "}{.spec.containers[*].image}{"\n"}{end}'
~~~

### Application proof

~~~bash
curl http://localhost:8888/
~~~

---

## 31. Questions from several students

### Student: "Why do we need both a Deployment and a Service?"

Answer:

> The Deployment controls the desired application Pods. The Service provides a stable network endpoint and selects the changing Pods. They solve different problems: lifecycle versus networking.

### Student: "Why not connect directly to the Pod IP?"

Answer:

> Pod IPs are temporary and change when Pods are recreated. A Service remains stable and updates its EndpointSlice as matching ready Pods change.

### Student: "Why does Argo CD need Kubernetes if it already reads Git?"

Answer:

> Git stores desired configuration, but Kubernetes runs the workload. Argo CD is the controller that translates repository state into Kubernetes resources.

### Student: "Is Argo CD the same as Kubernetes?"

Answer:

> No. Kubernetes schedules and reconciles workloads. Argo CD is an additional GitOps controller that reconciles Git state with Kubernetes state.

### Student: "Does Synced mean the website works?"

Answer:

> No. Synced means the live configuration matches Git. Health status and an application request are needed to prove runtime behavior.

### Student: "What happens if GitHub is unavailable?"

Answer:

> Existing Kubernetes resources may continue running, but Argo CD cannot fetch new desired state or reconcile new changes until repository access returns.

### Student: "What happens if Argo CD is unavailable?"

Answer:

> Existing Kubernetes resources usually continue running because Kubernetes controllers are separate. New Git changes will not be synchronized while Argo CD is unavailable.

### Student: "What happens if the Deployment controller is unavailable?"

Answer:

> Argo CD may successfully apply the Deployment object, but Kubernetes will not create or repair the expected ReplicaSet and Pods until the Deployment controller works again.

### Student: "Where is the real source of truth?"

Answer:

> For the application configuration, Git is the declared source of truth. The live cluster is the current state that Argo CD continuously compares against that declaration.

---

## 32. Mistakes that weaken your defense

Avoid these answers:

- "I copied the commands from the Internet."
- "Argo CD just deploys Docker containers."
- "The context is a namespace."
- "Synced means healthy."
- "The Service is the Pod."
- "The Pod IP is permanent."
- "I used kubectl set image because it was faster."
- "I printed the Secret to prove the key exists."
- "I do not know which namespace owns the resource."
- "The controller and the application are the same thing."

Replace them with evidence-based explanations:

~~~text
command → observation → conclusion
~~~

Example:

> kubectl get endpointslice showed one ready Pod address for the playground Service. Therefore the Service selector matched the Pod and the Service has a backend capable of receiving traffic.

---

## 33. Final evaluation story

Deliver the final demonstration in this order:

1. Show the VM and Docker environment.
2. Show the k3d cluster and kubectl context.
3. Show the Ready Kubernetes node.
4. Show argocd and dev namespaces.
5. Show healthy Argo CD Pods.
6. Show the Application object in argocd.
7. Explain its Git repository, branch, path, and dev destination.
8. Show the v1 image in Git and the running Pod.
9. Show the application response.
10. Change only v1 to v2 in iot-ochouati.
11. Commit and push.
12. Show Argo CD detecting and synchronizing the change.
13. Show the new Pod or rollout.
14. Show the v2 image running.
15. Show the changed application response.
16. Explain the nested reconciliation chain.

End with:

> The important proof is not only that the application works. The proof is that the application changed because Git changed, Argo CD reconciled the Git state, and Kubernetes rolled out the new desired state.

---

## 34. Personal answer template

For any unfamiliar evaluator question, use:

1. Define the object or command.
2. State its namespace or layer.
3. Explain its relationship to the other objects.
4. Show one command that provides evidence.
5. State what failure would look like.

Example:

> An EndpointSlice is a Kubernetes networking resource containing the addresses of ready endpoints for a Service. It belongs to the Service's namespace, dev in this case. The Service selector finds Pod labels, and EndpointSlices record the matching Pod addresses. I verify it with kubectl get endpointslice. If it has no addresses, I inspect the selector, labels, and Pod readiness.

This format lets you answer new questions even when the exact question was not rehearsed.

---

## 35. Final self-test

Answer these aloud without reading:

1. What runs inside the P3 VM?
2. What does k3d manage?
3. What does the kubectl context select?
4. Where does Argo CD run?
5. Where does the playground application run?
6. What does an Application object describe?
7. Why is the Application object in argocd?
8. Why are the Deployment and Service in dev?
9. How does Argo CD read the repository without credentials?
10. What does Synced mean?
11. What does Healthy mean?
12. What happens when the Pod is deleted?
13. What happens when Git changes from v1 to v2?
14. Why is kubectl set image not appropriate for the GitOps proof?
15. What would you inspect if the Service had no endpoints?
16. What would you inspect if Argo CD could not fetch Git?
17. What would you inspect if the Pod was ImagePullBackOff?
18. How do you prove that the v2 image is really running?

If you can answer these using the personal answer template, you are not merely operating the project—you understand it.

---

## 36. Final security and submission checklist

Before the final evaluation:

- confirm the iot-ochouati repository is public and its name contains the login of a group member;
- confirm the Application repository URL points to iot-ochouati;
- set app/deployment.yaml in iot-ochouati back to v1 and push, so the change to v2 can be shown;
- confirm the amejdoub repository contains p1, p2, and p3 at the required root paths;
- remove temporary credentials and debug files from Git;
- never commit the Argo CD private key;
- never commit kubeconfigs or private keys;
- confirm the v1 and v2 tags are visible and different;
- test the complete Git change and synchronization flow again;
- keep the deployment manifest and application response available as evidence.

The final evaluation state must satisfy the subject:

~~~text
public repository
repository name contains a group member's login (iot-ochouati)
Application points to the iot-ochouati URL
v1 and v2 proof works
~~~

