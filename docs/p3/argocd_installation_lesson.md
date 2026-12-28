# Argo CD Installation Lesson

This lesson explains what happens when Argo CD is installed into the P3 cluster.

The goal is not only to make the command work. The goal is to answer:

- What did the installation create?
- Why did Kubernetes create those objects?
- Which objects belong to Argo CD itself?
- What is a CRD?
- Why can an application be managed in another namespace?
- How do we prove the installation is healthy?

---

## 1. Starting point

Our infrastructure is:

~~~text
P3 VM
  └── Docker
        └── k3d
              └── K3s Kubernetes cluster
                    ├── argocd namespace
                    └── dev namespace
~~~

At this point:

- the cluster exists;
- the Kubernetes node is Ready;
- the argocd namespace exists;
- the dev namespace exists;
- Argo CD is not installed yet;
- no application is managed by Argo CD yet.

The installation places Argo CD's own control-plane components in argocd.

---

## 2. The central distinction

There are two different things:

~~~text
Argo CD itself
    ↓
The application that Argo CD manages
~~~

Argo CD itself is a Kubernetes application. It contains controllers and supporting services.

The managed application is a separate workload. In this project it will eventually run in dev.

~~~text
argocd namespace
├── Argo CD controller
├── Argo CD API server
├── Argo CD repository server
├── Redis
├── Argo CD Services
├── Argo CD Secrets
└── Argo CD Application object

dev namespace
├── application Deployment
├── ReplicaSet
├── application Pods
└── application Service
~~~

The Argo CD controller in argocd watches Git and manages resources in dev.

---

## 3. Understanding the installation command

The command is:

~~~bash
kubectl apply -n argocd \
  --server-side \
  --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
~~~

### kubectl apply

Apply sends desired object definitions to the Kubernetes API server.

Kubernetes compares the submitted desired state with the existing state and creates or updates objects as necessary.

This is a declaration of desired state, not a command that manually starts one process.

### -n argocd

This selects argocd as the default namespace for namespaced objects in the manifest.

Some objects are cluster-scoped and do not belong to any namespace. Examples include:

- CustomResourceDefinitions;
- ClusterRoles;
- ClusterRoleBindings.

Therefore -n argocd does not force every object into argocd.

### -f URL

The URL contains a collection of official Kubernetes YAML definitions.

The manifest can define:

- Deployments;
- StatefulSets;
- Services;
- ServiceAccounts;
- ConfigMaps;
- Secrets;
- Roles and bindings;
- CRDs.

### --server-side

Server-side apply lets the Kubernetes API server calculate and manage field ownership.

It is useful for large manifests and CRDs. The current official Argo CD guide uses it because some CRDs are too large for the annotation limit used by normal client-side apply.

### --force-conflicts

This allows the server-side operation to take ownership of fields when another field manager already owns them.

---

## 4. What is a Deployment?

A Deployment is a Kubernetes controller. It does not directly run a process. It describes the desired number and version of Pods and manages a ReplicaSet.

~~~text
Deployment
    ↓ creates/manages
ReplicaSet
    ↓ creates/manages
Pods
    ↓ contain
Containers
~~~

Argo CD commonly runs components such as:

- argocd-server;
- argocd-repo-server;
- argocd-dex-server;
- argocd-notifications-controller;
- argocd-applicationset-controller.

The exact set can change with the Argo CD version.

Inspect them:

~~~bash
kubectl get deployments -n argocd
kubectl get pods -n argocd
~~~

If a Deployment exists but its Pods are not Ready:

~~~bash
kubectl describe deployment <deployment-name> -n argocd
kubectl get pods -n argocd
kubectl describe pod <pod-name> -n argocd
kubectl logs <pod-name> -n argocd
~~~

---

## 5. What is a StatefulSet?

Some software needs stable identity or persistent behavior. Kubernetes provides the StatefulSet controller for that type of workload.

Depending on the Argo CD version, Redis may run as a StatefulSet.

Inspect it:

~~~bash
kubectl get statefulsets -n argocd
kubectl describe statefulset <statefulset-name> -n argocd
~~~

Do not assume every Argo CD component must be a StatefulSet. The manifest decides which controller is used.

---

## 6. What are Argo CD Pods?

Pods are the scheduled workload units.

A Pod may contain one or more containers. It receives a Pod IP, a lifecycle, container status, logs, and readiness information.

~~~bash
kubectl get pods -n argocd -o wide
~~~

Important columns:

- READY: ready containers divided by total containers;
- STATUS: broad lifecycle state;
- RESTARTS: how often containers restarted;
- IP: Pod network address;
- NODE: node hosting the Pod.

Running is not always enough. A Pod can be Running while its container is not Ready.

Inspect readiness:

~~~bash
kubectl get pods -n argocd
kubectl describe pod <pod-name> -n argocd
~~~

---

## 7. What are Services?

A Service provides a stable virtual network endpoint for a changing group of Pods.

Argo CD Pods can be recreated, so clients should not connect directly to a Pod IP. Services select Pods through labels.

~~~text
Service selector
      ↓
matching Pod labels
      ↓
EndpointSlices
      ↓
traffic forwarded to ready Pod IPs
~~~

Inspect Argo CD Services:

~~~bash
kubectl get services -n argocd
kubectl describe service <service-name> -n argocd
kubectl get endpointslices -n argocd
~~~

The Argo CD server Service is usually named argocd-server.

The Service may initially be ClusterIP, which means it is reachable inside the cluster only.

---

## 8. What is a CustomResourceDefinition?

Kubernetes has built-in resource types such as:

- Pod;
- Deployment;
- Service;
- ConfigMap;
- Secret;
- Namespace.

A CustomResourceDefinition, or CRD, extends the Kubernetes API with a new resource type.

A CRD is like teaching Kubernetes a new noun.

~~~text
Before the CRD:
Kubernetes understands Deployments and Services.

After the Argo CD CRD:
Kubernetes also understands Applications and AppProjects.
~~~

Check the CRDs:

~~~bash
kubectl get crd | grep argoproj
kubectl get crd applications.argoproj.io
kubectl describe crd applications.argoproj.io
~~~

The CRD does not represent one application. It defines the schema for the Application resource type.

---

## 9. What is an Argo CD Application object?

After the CRD exists, Kubernetes can accept an Argo CD Application object.

Conceptually:

~~~yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: playground
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/example/repository.git
    targetRevision: HEAD
    path: p3/confs/app
  destination:
    server: https://kubernetes.default.svc
    namespace: dev
  syncPolicy:
    automated: {}
~~~

Read it as five questions:

1. What kind of object is this? An Argo CD Application.
2. Where does the object itself live? In argocd.
3. Where are the desired manifests? In the Git repository and path.
4. Where should those manifests be applied? The cluster and namespace dev.
5. Is synchronization manual or automatic? The syncPolicy answers that.

The object is stored in Kubernetes, but its desired state points to Git.

~~~text
Application object in argocd
    ↓ tells Argo CD
Repository and path in Git
    ↓ contains
Deployment and Service manifests
    ↓ applied to
dev namespace
~~~

---

## 10. Why does Argo CD need permissions?

Argo CD is installed in one namespace, but it may manage resources in another namespace.

The application controller needs permission to:

- read the Application object;
- read Git repository content;
- compare desired objects with live objects;
- create resources in dev;
- update resources in dev;
- delete resources when desired state removes them;
- watch resource changes.

This is why the installation includes Roles, ClusterRoles, RoleBindings, and ClusterRoleBindings.

Inspect them:

~~~bash
kubectl get serviceaccounts -n argocd
kubectl get roles -n argocd
kubectl get rolebindings -n argocd
kubectl get clusterroles | grep argocd
kubectl get clusterrolebindings | grep argocd
~~~

A ClusterRole is a permissions object, not a workload.

---

## 11. What should happen after installation?

Run:

~~~bash
kubectl get pods -n argocd
kubectl get deployments -n argocd
kubectl get statefulsets -n argocd
kubectl get services -n argocd
kubectl get crd applications.argoproj.io
kubectl get all -n dev
~~~

Interpret the resource categories:

| Resource | Meaning |
|---|---|
| Pods | Argo CD processes are running |
| Deployments | Controllers for replicated components |
| StatefulSets | Stateful supporting components, depending on version |
| Services | Stable internal endpoints |
| CRDs | Kubernetes now understands Argo CD resource types |

At this stage, dev should still contain no application Deployment.

The installation is healthy when:

- Argo CD Pods become Running;
- their Ready count is correct;
- Deployments become Available;
- the Application CRD exists;
- no repeated failure events appear.

---

## 12. Investigation sequence

Start broad:

~~~bash
kubectl get pods -n argocd
kubectl get events -n argocd --sort-by=.lastTimestamp
~~~

Then inspect the failing resource:

~~~bash
kubectl describe pod <pod-name> -n argocd
kubectl logs <pod-name> -n argocd
~~~

| Symptom | First explanation to investigate |
|---|---|
| Pending | Scheduling, resources, or volume problem |
| ContainerCreating | Image pull, mount, or networking setup |
| ImagePullBackOff | Image name, registry, or network problem |
| CrashLoopBackOff | Container starts and repeatedly exits |
| 0/1 Running | Container runs but is not Ready |
| High restart count | Process repeatedly fails or is killed |

---

## 13. Prediction exercise

Answer before looking at the key.

### Question 1

If get pods in argocd shows several Pods, what do those Pods represent?

### Question 2

If get crd applications.argoproj.io succeeds, what changed in the Kubernetes API?

### Question 3

Will installing Argo CD create the application Deployment in dev immediately?

### Question 4

Why can the Argo CD controller in argocd create a Deployment in dev?

### Question 5

If an Argo CD Pod is Running but not Ready, is Argo CD necessarily healthy?

### Question 6

Why should application traffic use a Service instead of a Pod IP?

### Question 7

What is the difference between argocd-server and the Application object?

### Question 8

Why does -n argocd not move a CRD into the argocd namespace?

---

## 14. Answer key

1. They are running workload units for Argo CD components such as the API server, repository server, controller, and supporting services.
2. Kubernetes learned a new resource type and can now validate and store Argo CD Application objects.
3. No. Installing Argo CD installs the controller. The application Deployment appears after an Application object points to Git manifests and destination namespace dev.
4. The installation creates permissions that allow the controller to observe and manage resources in the target namespace.
5. No. Running means the process exists. Readiness determines whether Kubernetes considers it ready.
6. Pod IPs are temporary. A Service provides a stable endpoint and tracks matching ready Pods through EndpointSlices.
7. argocd-server is an Argo CD component providing API and UI access. The Application object is a custom resource describing the GitOps relationship.
8. A CRD is cluster-scoped. It defines a resource type for the whole Kubernetes API.

---

## 15. Teach-back challenge

Explain this without reading:

> We install Argo CD into the argocd namespace. The installation creates Pods, controllers, Services, permissions, and CRDs. The CRD teaches Kubernetes to understand Application objects. Later, an Application object in argocd tells the Argo CD controller to read manifests from Git and apply them to the dev namespace. Therefore Argo CD itself and the workload it manages are separate.

If you can explain that clearly, you are ready for the installation checkpoint.

---

## 16. Installation checkpoint

Run:

~~~bash
kubectl apply -n argocd \
  --server-side \
  --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
~~~

Then inspect:

~~~bash
kubectl get pods -n argocd
kubectl get deployments -n argocd
kubectl get statefulsets -n argocd
kubectl get services -n argocd
kubectl get crd applications.argoproj.io
kubectl get all -n dev
~~~

Do not create the Application object yet. Compare the real output with your predictions first.

---

## References

- Argo CD official Getting Started guide: https://argo-cd.readthedocs.io/en/stable/getting_started/
- Argo CD Application specification: https://argo-cd.readthedocs.io/en/stable/user-guide/application-specification/
- Kubernetes CustomResourceDefinitions: https://kubernetes.io/docs/concepts/extend-kubernetes/api-extension/custom-resources/
- Kubernetes Deployments: https://kubernetes.io/docs/concepts/workloads/controllers/deployment/
- Kubernetes Services: https://kubernetes.io/docs/concepts/services-networking/service/

