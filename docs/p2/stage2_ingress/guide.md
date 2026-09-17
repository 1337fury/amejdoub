# Stage 2 — Ingress and Host-Based Routing

This stage adds the single HTTP front door required by p2. The goal is
not merely to create an Ingress object; it is to understand the complete
request path and defend every routing field.

## Stage 2 outcome

One request reaches `192.168.56.110`, and its HTTP `Host` header chooses
the backend:

```text
Host: app1.com  → Service app1 → app1 Pods
Host: app2.com  → Service app2 → one of 3 app2 Pods
other Host      → Service app3 → app3 Pod
```

## Lesson 1 — resource versus controller

An **Ingress resource** is a Kubernetes object containing routing rules.
It is configuration, not a proxy. An **Ingress controller** is the
running software that watches those rules and configures a proxy. K3s
normally installs Traefik as its default controller.

Check the real cluster before relying on assumptions:

```bash
kubectl get pods,service -n kube-system | grep -i traefik
kubectl get ingressclass
```

Prediction: if you create an Ingress resource while no controller is
watching it, will the API object be accepted? Will HTTP routing actually
change? Explain the difference.

## Lesson 2 — Host matching

The client can connect to the same IP for every app. The HTTP request
contains a Host header:

```http
GET / HTTP/1.1
Host: app2.com
```

Ingress matches the host and path, then forwards to a **Service**. It
does not point directly at a Pod. The Service continues to select ready
Pods by labels, so Ingress does not need to change when app2 scales.

The important Ingress fields are:

| Field | Meaning |
| --- | --- |
| `apiVersion` | Ingress API schema, normally `networking.k8s.io/v1` |
| `kind` | Kubernetes resource type: `Ingress` |
| `metadata.name` | Name of this Ingress object |
| `spec.ingressClassName` | Which controller/class should implement it |
| `spec.rules[].host` | Host header to match; optional for catch-all rules |
| `spec.rules[].http.paths[]` | URL path matching rules |
| `pathType: Prefix` | `/` matches the root and descendant paths |
| `backend.service.name` | Destination Service name |
| `backend.service.port.number` | Destination Service port |
| `spec.defaultBackend` | Explicit fallback when no host/path rule matches |

## Lesson 3 — the p2 default requirement

The subject requires an unmatched Host to reach app3. A hostless rule
under `spec.rules` can act as a catch-all for HTTP traffic. An explicit
`spec.defaultBackend` is another way to define a fallback, but controller
behavior and interactions with other rules should be verified.

Before writing YAML, decide which representation you can explain most
clearly and verify with Traefik. The subject's example uses a hostless
rule for the third application.

## First exercise — inspect and predict

Run:

```bash
kubectl get ingressclass
kubectl get pods,service -n kube-system | grep -i traefik
kubectl get service app1 app2 app3
kubectl get endpointslices -l kubernetes.io/service-name=app1 -o wide
kubectl get endpointslices -l kubernetes.io/service-name=app2 -o wide
kubectl get endpointslices -l kubernetes.io/service-name=app3 -o wide
```

Then answer before writing the manifest:

1. Which component will implement the Ingress?
2. Which three Service names will the Ingress reference?
3. Why does the Ingress reference Service port 80 rather than a Pod IP?
4. What rule should handle `Host: unknown.example`?
5. Does the Ingress need three separate IP addresses?

## Second exercise — design on paper

Draw or write the skeleton of three rules without filling in the final
answer from another document:

```text
rule 1: host ______, path /, service ______, port ______
rule 2: host ______, path /, service ______, port ______
rule 3: host ______, path /, service ______, port ______
```

Rule 3 is deliberately different: it must not require a particular Host
header. Make sure every backend Service already exists in the same
namespace as the Ingress.

## Verification plan (after review)

```bash
kubectl apply --dry-run=server -f /vagrant/confs/<ingress-file>.yaml
kubectl apply -f /vagrant/confs/<ingress-file>.yaml
kubectl get ingress
kubectl describe ingress <ingress-name>
```

Test the actual HTTP Host header:

```bash
curl -i -H 'Host: app1.com' http://192.168.56.110/
curl -i -H 'Host: app2.com' http://192.168.56.110/
curl -i -H 'Host: unknown.example' http://192.168.56.110/
```

Do not call the routing successful from `kubectl get ingress` alone.
That proves the resource exists; the curl responses prove the controller
implemented the intended behavior.

## Diagnosis order

If a request is wrong, inspect from outside inward:

```bash
kubectl get ingress
kubectl describe ingress <ingress-name>
kubectl get service app1 app2 app3
kubectl get endpointslices -l kubernetes.io/service-name=<service>
kubectl get pods -l app=<app> -o wide
kubectl logs -n kube-system deploy/traefik
```

Interpretation:

- wrong app: Host rule or catch-all rule is wrong;
- 404 from the controller: no rule matched or controller default behavior;
- service/backend error: Service name or port is wrong, or no endpoints;
- connection failure at `.110`: check Traefik Service/listeners and VM network;
- correct page: verify all three Host cases, including the fallback.

## Defense teach-back

Explain this sentence in your own words:

> Ingress chooses a Service; the Service chooses a ready Pod.

Then explain why app2's three replicas can change without changing the
Ingress manifest.
