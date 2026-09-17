# Stage 2 Ingress Playground

Use these as controlled experiments after the main p2 Ingress works.
Always predict the result before changing anything, and restore the
working manifest afterward.

## Experiment A — Host header versus destination IP

Compare:

```bash
curl -i -H 'Host: app1.com' http://192.168.56.110/
curl -i -H 'Host: app2.com' http://192.168.56.110/
curl -i -H 'Host: unknown.example' http://192.168.56.110/
```

The destination IP is identical. Only the HTTP Host header changes.

## Experiment B — wrong Service name

In a temporary copy of the Ingress, change one backend Service name to a
name that does not exist. Apply it, inspect `kubectl describe ingress`,
and curl the matching Host. Observe the difference between an accepted
Ingress object and a usable backend. Restore the correct name.

## Experiment C — wrong selector behind a valid Ingress

Temporarily change a Service selector so it matches no Pods. The Ingress
rule can still look correct, but the Service EndpointSlice becomes empty.
Curl the matching Host, then repair the selector. This separates the
Ingress layer from the Service layer.

## Experiment D — remove the host from the app3 rule

Predict why a hostless rule can catch requests that do not match app1 or
app2. Test a known Host and an unknown Host, then restore the intended
rules. Be careful: multiple overlapping catch-all rules are ambiguous
and should not be used in the final project.

## Experiment E — scale app2 without changing Ingress

After the final Ingress works:

```bash
kubectl scale deployment app2 --replicas=4
kubectl get endpointslices -l kubernetes.io/service-name=app2 -o wide
```

The Ingress remains unchanged. The Service's backend list changes because
it follows Pods selected by `app: app2`.
