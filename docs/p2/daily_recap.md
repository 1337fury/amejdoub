# Part 2 Daily Recap and Practice Guide

Use this as a short active-recall session before continuing p2. Read the
questions first, answer from memory, then reveal the notes and run the
checks. The goal is to understand the system well enough to predict what
it will do and explain the evidence—not just remember commands.

**Resume point:** app1's ConfigMap, Deployment, and Service are already
applied and healthy. The next action is to smoke-test app1's page, then
build app2 together. Do not start Ingress yet.

---

## 1. Part 2: the goal in one picture

The subject asks for one VM running K3s in server mode and three web
applications. Requests go to `192.168.56.110`; the HTTP `Host` value
chooses the app:

| Request Host | Expected app |
| --- | --- |
| `app1.com` | app1 |
| `app2.com` | app2 |
| anything else / default | app3 |

App2 must have **three replicas**. The subject intentionally omits the
Ingress configuration from its example: you must be able to show and
explain it at the defense. These are subject requirements, not optional
design choices. See the source [subject, Part 2](../../en.subject.pdf)
and the project-level explanation in [understanding_p2.md](understanding_p2.md).

| Stage | Purpose | Current state |
| --- | --- | --- |
| VM + K3s | One VM, server mode, fixed IP | Running; node Ready |
| Stage 1 | Three Deployments and Services, each app distinct | app1 deployed; app2/app3 not built yet |
| Stage 2 | Ingress host rules and app3 default | Not started |
| Final verification | Test all Hosts at `.110`, including unknown Host | Not started |

### Recall before reading on

1. What requirement changes between p1's two-node cluster and p2?
2. Which object should handle a request's `Host` header?
3. Why does app2 need a Service if its Deployment already has three replicas?

<details><summary>Answers</summary>

1. p2 has one VM and a K3s server; there is no agent/worker join.
2. The Ingress controller applies the rules declared in an Ingress resource.
3. The Service gives clients one stable address and selects the changing
   set of app2 Pods. The Ingress routes to the Service, not directly to
   individual Pods.

</details>

---

## 2. The mental model: desired state and request flow

### Desired state

Kubernetes objects are declarations. A Deployment says what should be
true; controllers keep comparing that desired state with what exists and
reconcile differences. A Deployment manages a ReplicaSet, which creates
and replaces Pods. If one of its Pods is deleted, the ReplicaSet makes a
replacement. The replacement has a new Pod identity and normally a new
Pod IP.

```text
Deployment (desired replica count and Pod template)
    └── ReplicaSet (keeps that count)
          └── Pods (run the containers)
```

The selector and template labels are the link: the Deployment's
`spec.selector.matchLabels` must match
`spec.template.metadata.labels`. A Service independently uses its own
`spec.selector` to find Pods. Kubernetes does not infer that a Service
belongs to a Deployment just because the names are similar.

### Request flow in the completed project

```text
browser/curl to 192.168.56.110 with Host: app2.com
        ↓
Traefik Ingress Controller reads the Ingress rules
        ↓
Service app2 selects ready app2 Pods
        ↓
one of app2's three Pods serves the response
```

The roles are different:

| Resource/component | Job | Stable or disposable? |
| --- | --- | --- |
| Pod | Runs one or more containers | Disposable; can be replaced |
| Deployment | Declares Pod template and replica count | Desired-state controller |
| Service | Stable cluster address for matching Pods | Stable while the Service exists |
| Ingress resource | Declares HTTP host/path → Service rules | Configuration object |
| Ingress controller (Traefik) | Implements those rules as a proxy | Running software |

Official background: [Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/),
[Services](https://kubernetes.io/docs/concepts/services-networking/service/),
and [Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/).

---

## 3. YAML and Kubernetes objects: how to read a manifest

YAML is the file format. `kind` is a Kubernetes field that says which
resource type the document describes. A typical object has:

```yaml
apiVersion: ...   # API group/version that defines the schema
kind: ...         # resource type, such as Deployment or Service
metadata:         # identity: name, namespace, labels, annotations
spec:             # desired configuration for most resources
status:           # observed state, normally written by Kubernetes
```

This is a useful pattern, not a rule that every kind has exactly the
same fields. A ConfigMap is a notable exception: it stores `data` and
`binaryData` directly, rather than a `spec` block. Do not put generated
runtime `status` in the manifests you author.

Use the API's own schema help instead of guessing field names:

```bash
kubectl explain deployment
kubectl explain deployment.spec.template.spec
kubectl explain configmap
kubectl explain service.spec
```

For nested fields, append the path you want to inspect, for example
`kubectl explain pod.spec.volumes.configMap`.

### Imperative commands and declarative files

Commands like `kubectl create deployment ...` ask Kubernetes to create
an object immediately. `--dry-run=client -o yaml` instead asks kubectl
to construct and print a candidate object locally; it does not send it
to the API server. Shell redirection (`> file.yaml`) saves that printed
text. `kubectl apply -f file.yaml` submits the declared configuration
and can be run again after edits to reconcile the live object with the
file.

```bash
# Generate a starting point without creating a Deployment in the cluster
kubectl create deployment app1 --image=nginx --replicas=1 --dry-run=client -o yaml > /vagrant/confs/app1-deployment.yaml

# Review the generated file before applying it
cat /vagrant/confs/app1-deployment.yaml
```

Generated YAML may include defaults and empty maps such as
`resources: {}`. Understand them before simplifying; optional empty
fields are usually removable, but not every `{}` has a universal meaning.
Remove `status` from authored manifests. The official
[kubectl apply reference](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_apply/)
describes applying YAML/JSON configuration.

**Shell location matters:** when you SSH into the VM, `/vagrant` is the
shared folder corresponding to the host's `p2/` directory. From inside
the VM, use `/vagrant/confs/...`, not `p2/confs/...`.

```text
Host: p2/confs/app1-deployment.yaml
                 ↕ shared mount
Guest: /vagrant/confs/app1-deployment.yaml
```

One-line commands are easiest while learning. If a multiline paste is
broken around `\`, flags can be interpreted as separate shell commands
or files. If suspicious files named `--image=nginx` appear in `/vagrant`,
inspect them and remove only those accidental files, using `rm -- <name>`
so `rm` treats a flag-looking name as a filename.

---

## 4. ConfigMap: HTML data becomes a file in the container

The app uses the stock nginx image, so each app needs its own page. A
ConfigMap stores plain configuration data. When mounted as a volume,
each selected ConfigMap key becomes a file and its value becomes the
file contents.

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: app1-config
data:
  index.html: |
    <h1>Hello from APP1</h1>
```

Here, `index.html` is the key/filename. The indented block after `|` is
its file content. nginx serves its web root at
`/usr/share/nginx/html`; therefore this key makes the mounted file
`/usr/share/nginx/html/index.html`, the page nginx returns for `/`.

Two Pod-template pieces mount it:

```yaml
spec:                                  # Pod spec
  volumes:
    - name: nginx-volume               # local volume handle
      configMap:
        name: app1-config              # ConfigMap metadata.name
  containers:
    - name: nginx
      image: nginx
      volumeMounts:
        - name: nginx-volume           # must match volumes[].name
          mountPath: /usr/share/nginx/html
```

There are two `name` fields with different meanings:

1. `volumes[].name` and `volumeMounts[].name` match each other inside
   the Pod template. This is a local reference.
2. `volumes[].configMap.name` matches the ConfigMap's
   `metadata.name` (`app1-config`).

ConfigMaps are namespaced resources, so the ConfigMap and the Pod that
uses it must be in the same namespace. With no explicit namespace in our
manifests, kubectl uses the current namespace, presently `default`.
ConfigMaps are for non-secret data; credentials belong in a Secret.

Official reference: [ConfigMaps](https://kubernetes.io/docs/concepts/configuration/configmap/).

---

## 5. Deployment: match the selector, template, and replica count

The app1 Deployment declares one nginx Pod. These three values are the
important identity chain:

```yaml
metadata:
  name: app1
spec:
  replicas: 1
  selector:
    matchLabels:
      app: app1
  template:
    metadata:
      labels:
        app: app1
```

- `metadata.name` names the Deployment object.
- `spec.replicas` is the desired number of Pods.
- `spec.selector.matchLabels` tells the Deployment which Pods it owns.
- `template.metadata.labels` labels the Pods it creates; these labels
  must satisfy the selector.
- `template.spec` describes each Pod: containers, image, volumes,
  mounts, ports, probes, and other Pod settings.

Changing `spec.replicas` changes the desired count; it does not rename or
delete the Deployment object. The Deployment normally uses a
RollingUpdate strategy when its Pod template changes. Don't overstate
that as “bad Pods can never affect traffic”: actual availability depends
on readiness, the rollout strategy, and the workload. Learn the basic
controller chain first.

---

## 6. Service: stable name and selector-based backends

Pods can be replaced and their IPs change. A Service gives clients a
stable virtual IP and DNS name while Kubernetes tracks matching Pod
backends. The selector is the critical link:

```yaml
spec:
  selector:
    app: app1                 # must match Pod labels
  ports:
    - port: 80                # port clients use on the Service
      targetPort: 80           # destination port on the selected Pod
  type: ClusterIP
```

`ClusterIP` is the default Service type and is intended for access from
inside the cluster. In this project, Ingress sends requests to the
Services. `port` and `targetPort` happen to both be 80; they represent
different sides of the mapping and need not always have the same value.

Check the full chain, not just whether the Service object exists:

```bash
kubectl get service app1
kubectl get pods -l app=app1 --show-labels
kubectl get endpoints app1
kubectl get endpointslices -l kubernetes.io/service-name=app1
```

The selector must match ready Pod labels. A Service can exist and look
valid while having no backends. Empty endpoints usually point to a
selector mismatch, no matching Pods, or Pods that are not ready. Current
Kubernetes represents Service backends with EndpointSlices; `Endpoints`
is still a convenient quick inspection command but is deprecated in
newer Kubernetes releases. Official references:
[Services](https://kubernetes.io/docs/concepts/services-networking/service/)
and [EndpointSlices](https://kubernetes.io/docs/concepts/services-networking/endpoint-slices/).

### Important port-forward nuance

```bash
kubectl port-forward svc/app1 8080:80
```

This is a convenient temporary content smoke test. `8080` is the local
listening port; `80` is the Service port. Kubectl selects a Pod for the
Service and forwards to it. **It is not a full test of normal Service
ClusterIP load-balancing/data-plane traffic**, and it does not test
Ingress. The official
[port-forward reference](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_port-forward/)
explains the selected-Pod behavior.

By default the local listener is on localhost of the machine running
kubectl. In our current workflow, kubectl runs inside the VM, so curl
from a second SSH session inside that VM:

```bash
# VM terminal 1; leave running
kubectl port-forward svc/app1 8080:80

# VM terminal 2 (or a second host terminal running vagrant ssh)
curl -i http://127.0.0.1:8080
```

Stop the foreground port-forward with `Ctrl+C`. It is temporary and
does not change the Service or expose it permanently.

---

## 7. Current p2 files and live cluster (checked 2026-09-16)

### Files on disk

```text
p2/
├── Vagrantfile
├── scripts/k3s_server_install.sh
└── confs/
    ├── app1.configmap.yaml
    ├── app1-deployment.yaml
    └── app1-service.yaml
```

The ConfigMap filename uses a dot (`app1.configmap.yaml`); this is only
a filename. The Kubernetes object is named by `metadata.name:
app1-config`.

### Vagrant and K3s

- VM: `abdeel-oS`, `ubuntu/jammy64`, VirtualBox, 2 CPUs / 2048 MB.
- Private IP: `192.168.56.110`.
- K3s: server mode; no worker in p2.
- The install script pins node/advertise/TLS addresses to `.110` and
  Flannel to `enp0s8`, installs standalone kubectl, and configures the
  vagrant user's kubeconfig.
- The K3s token permission change used by p1's worker join is not needed
  in p2 because there is no worker joining.

The subject says “latest stable version.” Before final submission,
recheck that the chosen Ubuntu box satisfies the subject's wording; the
current p2 box is Ubuntu 22.04 (`jammy64`). Box availability and what
counts as current can change, so verify against the subject and the
provider before changing a working VM.

### Live Kubernetes state observed

The VM was running and node `abdeel-os` was `Ready` at
`192.168.56.110`. In namespace `default`:

- ConfigMap `app1-config` contains `index.html` with `<h1>Hello from APP1</h1>`.
- Deployment `app1` has desired/ready replicas `1/1`.
- Its nginx Pod was `Running` and `Ready` at `10.42.0.17`.
- Service `app1` is `ClusterIP`, port `80`, selector `app: app1`.
- Service endpoint observed: `10.42.0.17:80`.
- Port-forward + curl content test had **not yet been reported complete**.

The cluster objects were created on 2026-08-13 and remained present at
the 2026-09-16 check. To recheck before work, don't rely on this saved
snapshot:

```bash
cd /home/fury/Desktop/1337/IOT/p2
vagrant status
vagrant ssh abdeel-oS -c 'kubectl get nodes -o wide'
vagrant ssh abdeel-oS -c 'kubectl get configmap,deployment,service app1'
vagrant ssh abdeel-oS -c 'kubectl get pods -l app=app1 -o wide'
vagrant ssh abdeel-oS -c 'kubectl get endpoints app1'
```

---

## 8. What has happened so far, in learning order

1. **Compared p1 and p2.** p1 practiced server/agent cluster joining;
   p2 focuses on workloads and HTTP routing on one node.
2. **Recalled the K3s server flags from p1:**
   `--write-kubeconfig-mode 644`, `--node-ip`, `--tls-san`,
   `--advertise-address`, and `--flannel-iface`. p2 removes the worker
   token chmod because it serves no join workflow here.
3. **Booted the p2 VM and installed K3s.** The node became Ready.
4. **Learned the `/vagrant` mount.** Inside the guest it maps the host's
   `p2/`; use `/vagrant/confs` when generating files from the guest.
5. **Generated a Deployment starting point** with `kubectl create ...
   --dry-run=client -o yaml`, then learned to inspect and edit rather
   than blindly keep every generated field.
6. **Built a ConfigMap.** Its `index.html` key becomes a file under the
   nginx web root when mounted.
7. **Added a ConfigMap volume and container volumeMount** to app1's
   Deployment. The volume name and ConfigMap object name are distinct
   references.
8. **Created the Service.** Confirmed its selector `app: app1` matches
   the Pod template label, and inspected its live endpoint.
9. **Applied and inspected app1.** Current objects and Pod are healthy;
   the HTTP smoke test through port-forward is the next practice task.

---

## 9. Resume here: app1 smoke test

### Predict first

Without running the command, say what response you expect and name each
hop from curl to nginx. Also say what this test does **not** prove.

### Run it

In terminal 1 on the host:

```bash
cd /home/fury/Desktop/1337/IOT/p2
vagrant ssh abdeel-oS
kubectl port-forward svc/app1 8080:80
```

Leave the foreground command running. Open a second host terminal:

```bash
cd /home/fury/Desktop/1337/IOT/p2
vagrant ssh abdeel-oS -c 'curl -i http://127.0.0.1:8080'
```

Expected evidence: HTTP `200`, then the app1 HTML. If it fails, investigate
in this order rather than editing random YAML:

```bash
kubectl get pod,service app1 -o wide
kubectl get endpoints app1
kubectl describe pod -l app=app1
kubectl logs deployment/app1
```

Tell your tutor/model: your prediction, the HTTP status/body, and which
command helped if it failed. Then stop port-forward with `Ctrl+C`.

**Teach-back:** explain why a Deployment can be Ready but the page could
still be wrong (think ConfigMap key, mount path, or content), and why a
Service with no matching endpoints would fail differently.

---

## 10. Next build: app2, then app3

Don't copy three files and blindly replace text. For app2, reason through
each identity and reference before applying:

| Field | app1 now | What app2 must use |
| --- | --- | --- |
| ConfigMap `metadata.name` | `app1-config` | Unique app2 name |
| ConfigMap data key | `index.html` | Keep `index.html` |
| HTML body | identifies APP1 | Must identify APP2 |
| Deployment `metadata.name` | `app1` | `app2` |
| Deployment replica count | `1` | **`3`** |
| Deployment selector + Pod labels | `app: app1` | Match each other as `app: app2` |
| Volume's ConfigMap reference | `app1-config` | Must match app2 ConfigMap name |
| Service name + selector | `app1`, `app: app1` | `app2`, selector `app: app2` |

After writing app2's files, predict whether each selector/reference
matches before running `kubectl diff -f ...` / `kubectl apply -f ...`.
Then inspect Deployment, Pods, Service and EndpointSlices. App3 repeats
the same pattern with its own names, labels, ConfigMap, and page.

### Prove app2's replicas serve traffic

`kubectl get pods` showing three Ready Pods proves the replica controller
has three Ready replicas. It does **not alone prove** requests through
the Service are reaching all of them. A direct `kubectl exec` into the
Deployment also bypasses the Service. To prove distribution, send
multiple separate HTTP requests **from inside the cluster to the app2
Service DNS name**, and make each response identify which Pod answered.
The current static page says only APP2, so plan how to expose per-Pod
identity (for example, a small app that returns its hostname) before
claiming you have demonstrated balancing. Kubernetes balances network
traffic according to the Service implementation; request reuse,
connection tracking, and the test client can affect what repeated curls
show.

Useful evidence to collect:

```bash
kubectl get deployment app2
kubectl get pods -l app=app2 -o wide --show-labels
kubectl get endpointslices -l kubernetes.io/service-name=app2 -o wide
```

The actual traffic test will be designed together once the app2 objects
are ready. Don't use a loop of `kubectl exec deploy/app2` as proof of
Service balancing; it chooses a Pod for exec, rather than making a
Service request.

---

## 11. Stage 2: Ingress concepts to learn after Stage 1

An Ingress is an HTTP routing configuration, not the proxy process
itself. The Ingress controller is the software that watches the rules
and implements them. K3s commonly installs Traefik as its packaged
Ingress controller; verify it on this VM before relying on that
assumption:

```bash
kubectl get pods,service -n kube-system | grep -i traefik
kubectl get ingressclass
```

Ingress rules can match a Host and path and then route to a Service and
port. For the subject's default app3 behavior, an unmatched host must
have a rule/backend that actually sends it to app3; do not assume every
controller automatically chooses app3. The Kubernetes Ingress docs
explain the optional host rule and default backend behavior. Test all
three cases only after app1/app2/app3 work independently:

```bash
curl -i -H 'Host: app1.com' http://192.168.56.110/
curl -i -H 'Host: app2.com' http://192.168.56.110/
curl -i -H 'Host: unknown.example' http://192.168.56.110/
```

`curl -H` changes the HTTP Host header; it does not require public DNS
for `app1.com`. A browser-friendly alternative is mapping these names to
`.110` in the host's `/etc/hosts` file. Official reference:
[Ingress rules and host-based virtual hosting](https://kubernetes.io/docs/concepts/services-networking/ingress/).

---

## 12. Daily 10-minute mastery routine

Do this before asking for the next build step:

1. **2 min — retrieve:** explain Pod → Deployment → ReplicaSet → Service
   without looking.
2. **2 min — predict:** choose one command in §9 or §10 and predict the
   output/failure before running it.
3. **3 min — inspect:** run one check and point to the line that confirms
   or disproves your prediction.
4. **2 min — diagnose:** say what layer you would inspect next if that
   check failed and why.
5. **1 min — teach back:** explain the concept in plain language, as if
   defending the design to an evaluator.

Keep a tiny log after each practice: `prediction → evidence → correction
→ one-sentence explanation`. Revisit missed questions tomorrow and again
in three days; rereading everything every day is less useful than
retrieving the parts you nearly forgot.

---

## 13. Self-test (answer before opening)

1. What is the difference between the Service's `port` and
   `targetPort`?
2. Which two names connect a ConfigMap to a Pod volume, and which two
   names connect that volume to a container mount?
3. If a Service has no endpoints, name three likely causes.
4. Does `kubectl port-forward svc/app1 8080:80` prove normal ClusterIP
   load-balancing? Why or why not?
5. What labels must match for the Deployment to manage its Pods? Which
   labels must match for the Service to select those Pods?
6. Why doesn't `kubectl get pods` showing three Ready app2 replicas by
   itself prove Service load-balancing?
7. What must the Ingress rule/backend do for an unknown Host to show
   app3?
8. In which namespace are the current p2 objects, and what decides that?

<details><summary>Answers</summary>

1. `port` is the Service-facing port; `targetPort` is the destination
   port on a selected Pod.
2. `volumes[].configMap.name` references ConfigMap `metadata.name`;
   `volumeMounts[].name` references `volumes[].name`.
3. Selector mismatch, no matching Pods, or matching Pods not Ready are
   common causes; also check namespace and port configuration.
4. No. It is a convenient smoke test and kubectl selects a backing Pod
   to forward to; it does not exercise normal Service ClusterIP
   balancing.
5. Deployment `spec.selector.matchLabels` must match
   `spec.template.metadata.labels`; Service `spec.selector` must match
   the labels on those Pods.
6. Replica count is controller state; it doesn't show requests went
   through the Service or which backend answered.
7. Include a catch-all hostless HTTP rule or a correctly configured
   default backend pointing to Service app3, then test it with an
   unmatched Host.
8. `default`; absent an explicit `metadata.namespace`, kubectl uses the
   current context namespace (normally `default`).

</details>

---

## Authoritative references

- [Kubernetes objects and desired state](https://kubernetes.io/docs/concepts/overview/working-with-objects/)
- [Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/)
- [ConfigMaps](https://kubernetes.io/docs/concepts/configuration/configmap/)
- [Services](https://kubernetes.io/docs/concepts/services-networking/service/)
- [EndpointSlices](https://kubernetes.io/docs/concepts/services-networking/endpoint-slices/)
- [Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/)
- [kubectl apply](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_apply/)
- [kubectl port-forward](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_port-forward/)

---

## 14. P2 completed: Ingress verification (2026-09-17)

The three app resources and the Ingress are now working on the p2 VM.
The verified cluster state is:

| Resource | Evidence |
| --- | --- |
| Node | `abdeel-os` Ready at `192.168.56.110` |
| app1 Deployment | `1/1` available |
| app2 Deployment | `3/3` available |
| app3 Deployment | `1/1` available |
| app1 Service | ClusterIP `10.43.127.241`, one endpoint |
| app2 Service | ClusterIP `10.43.26.15`, three endpoints |
| app3 Service | ClusterIP `10.43.59.161`, one endpoint |
| Ingress | class `traefik`, address `192.168.56.110` |

The live Ingress rules showed:

```text
app1.com       / → app1:80 → 10.42.0.22:80
app2.com       / → app2:80 → 10.42.0.23:80, 10.42.0.24:80, 10.42.0.27:80
no matching host / → app3:80 → 10.42.0.28:80
```

The final routing tests returned the expected distinct pages:

```bash
curl -i -H 'Host: app1.com' http://192.168.56.110/
curl -i -H 'Host: app2.com' http://192.168.56.110/
curl -i -H 'Host: unknown.example' http://192.168.56.110/
```

The first request returned APP1, the second APP2, and the unmatched Host
returned APP3. This proves the complete path:

```text
client → VM IP → Traefik → Ingress rule → Service → EndpointSlice → Pod
```

### The indentation bug we diagnosed

This is valid YAML but the wrong Kubernetes meaning:

```yaml
rules:
  - host: app1.com
  - http:                 # a new rule, not part of app1.com
```

The correct structure nests `http` inside the same list item:

```yaml
rules:
  - host: app1.com
    http:
      paths:
        - path: /
          pathType: Prefix
```

This was an important lesson: syntax validation can succeed while the
configuration's behavior is wrong. `kubectl apply --dry-run=server`
checks the API schema; curl checks the actual routing behavior.

### P2 defense rehearsal

Answer these aloud before looking at the answers:

1. Why does p2 use one VM while p1 used two?
2. What is the difference between an Ingress resource and Traefik?
3. Why does the Ingress point to Services instead of Pod IPs?
4. How does `app2.com` reach one of three app2 Pods?
5. What does `spec.rules[].host` control?
6. Why does the app3 rule have no `host` field?
7. What is the difference between a Service `port` and `targetPort`?
8. What would an empty EndpointSlice suggest?
9. If an app2 Pod is deleted, which IP stays stable: the Pod IP or the
   Service ClusterIP?
10. Why can `kubectl apply --dry-run=server` succeed while routing is
    still incorrect?

<details><summary>Answers</summary>

1. p1 practices joining a server and worker; p2 focuses on workloads and
   HTTP routing, so one K3s server is sufficient.
2. The Ingress is the declarative routing object. Traefik is the running
   Ingress controller that watches it and forwards requests.
3. Pod IPs are disposable. Services provide stable names/IPs and select
   current ready Pods through labels and EndpointSlices.
4. Traefik matches `Host: app2.com`, sends traffic to Service `app2:80`,
   and the Service routes to one of its three ready endpoints.
5. It specifies which HTTP Host header a rule matches.
6. It is the catch-all rule for requests whose Host does not match app1
   or app2, so it sends them to app3.
7. `port` is the port exposed by the Service; `targetPort` is the port on
   the selected Pod.
8. The Service currently has no usable matching backends: commonly a
   selector mismatch, no matching Pods, or Pods that are not Ready.
9. The Pod IP changes when it is replaced; the Service ClusterIP stays
   stable.
10. The YAML can satisfy the schema while expressing separate or wrong
    rules. Runtime HTTP tests are required to verify behavior.

</details>

### Final p2 checklist

- [x] One VM with K3s server mode and IP `192.168.56.110`.
- [x] app1, app2, and app3 each have a ConfigMap, Deployment, and Service.
- [x] app2 has three Ready replicas.
- [x] Service selectors match Pod labels.
- [x] Services have live endpoints.
- [x] Ingress routes app1.com to app1.
- [x] Ingress routes app2.com to app2.
- [x] A hostless fallback routes unmatched Hosts to app3.
- [x] Curl tests verified all three responses.

P2 is complete. Preserve the working state, commit the manifests and
documentation, and begin p3 only after completing the defense rehearsal.
