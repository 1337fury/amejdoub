# 🧭 Stage 1 Guide — Building app1, app2, app3 for Real

Scope: get all three apps running as real Deployments + Services, written
as YAML in `p2/confs/`, verified working. **Ingress/host-routing is Stage
2, not here** — don't jump ahead.

This is a guide, not a solution — no finished YAML lives in this file.
Every step is hints and checkpoint questions. You write the files; I check
your reasoning and, when you want, verify the live result on the VM.

Companion docs: [understanding_p2.md](../understanding_p2.md) (why each
piece exists), [learning_plan.md](../learning_plan.md) Sessions 1–3
(Pods/Deployments/Services concepts), [playground.md](playground.md) (the
one new skill this stage needs that the sandbox sessions didn't cover:
writing *declarative* YAML instead of imperative commands).

---

## Step 0 — decide the app content

You need 3 apps that return **visibly different, identifiable output** —
the whole point is proving the right one answers. Simplest path: one
nginx image per app, each serving a different static `index.html` via a
**ConfigMap** mounted into the container.

**New concept, quickly:** a ConfigMap is just a Kubernetes object that
holds arbitrary key/value data (in our case, an HTML file's contents) that
you can *mount into a Pod as a file*. Instead of baking custom content
into a custom image, you keep the stock `nginx` image and hand it a
different `index.html` at runtime.

Before writing anything: run this and read the output —
```bash
kubectl explain configmap
kubectl explain pod.spec.volumes
kubectl explain pod.spec.containers.volumeMounts
```
Answer for yourself: what two things does a Pod need in its spec to
actually get a ConfigMap's content onto disk inside a container — one
thing at the Pod level, one thing at the container level?

If you'd rather build custom apps instead of nginx+ConfigMap, that's
valid too — same Deployment/Service shape either way, just skip the
ConfigMap step and use your own image.

---

## Step 1 — scaffold, don't memorize the schema

Nobody writes a Deployment YAML from a blank file from memory in the real
world either. Use the cluster itself to generate a starting point:
```bash
kubectl create deployment app1 --image=nginx --replicas=1 \
  --dry-run=client -o yaml > p2/confs/app1-deployment.yaml
```
`--dry-run=client` builds the object and prints it **without sending it
to the cluster** — a real, valid manifest, generated for you.

Open the file. Before touching anything else, answer:
- Which parts of this generated YAML do you actually need to keep for
  Stage 1's purposes, and which are boilerplate you could delete?
- What's **missing** from this bare output that you'll need to add for
  the ConfigMap-mounted content to work (tie back to Step 0's question)?

Do the same for a Service:
```bash
kubectl create service clusterip app1 --tcp=80:80 --dry-run=client -o yaml > p2/confs/app1-service.yaml
```
Compare this Service's `selector` against your Deployment's
`spec.template.metadata.labels`. Do they actually match? (This is the
exact failure mode from Session 3's breakage drill — except now it's your
own hand-written YAML, not a `kubectl expose` command doing the matching
for you automatically.)

---

## Step 2 — app1, end to end

Write the ConfigMap (if you went that route), Deployment, and Service for
`app1` in `p2/confs/`. Before running `kubectl apply`, predict: will
`kubectl apply -f p2/confs/` behave differently from the `kubectl create`
commands you've used so far in the sandbox? (Hint: what happens if you
run the exact same `apply` command twice in a row?)

Apply it, then verify **without** touching Ingress:
```bash
kubectl get pods,svc -l app=app1
kubectl port-forward svc/app1 8080:80
# in another terminal:
curl http://localhost:8080
```
Checkpoint: does the response actually show app1's distinct content? If
not — before asking me — go run `kubectl describe pod <app1-pod>` and
`kubectl logs <app1-pod>` yourself first. What do they tell you?

---

## Step 3 — app2, with the load-balancing proof that actually matters here

Same shape as Step 2, but `replicas: 3`. This time, actually prove the
Service is load-balancing across all 3 — for real, not the sandbox
`busybox` loop version:
```bash
kubectl get pods -l app=app2 -o wide
for i in 1 2 3 4 5 6; do kubectl exec deploy/app2 -- hostname; done 2>/dev/null
```
(If that only ever hits one pod because `kubectl exec deploy/x` always
picks the same target pod, think back to Session 3 — what's the actual
correct way to send repeated *requests through the Service* rather than
`exec`-ing directly into a deployment?)

Checkpoint: what specifically would you look at to prove to an evaluator,
live, that all 3 replicas are real and serving traffic — not just that
`kubectl get pods` shows `3/3`?

---

## Step 4 — app3, the default

Same pattern again. Nothing new conceptually — this repetition is
deliberate, it's what makes Step 2's process actually stick instead of
being a one-off you copy-pasted your way through.

---

## Stage 1 exit checklist

Don't move to Stage 2 (Ingress) until every one of these is something
*you* verified, not something you assume:

- [ ] 3 Deployments exist, all pods `Ready` (`kubectl get deployments`)
- [ ] app2 specifically shows `3/3` and you've proven traffic actually
      spreads across replicas, not just that the count is right
- [ ] 3 Services exist, and `kubectl get endpoints` shows real pod IPs
      behind each one (not empty — that's the Session 3 bug, hand-written
      YAML makes it easy to reintroduce)
- [ ] Each app's content is genuinely distinguishable when curled
      directly (via port-forward), with zero involvement from Ingress
- [ ] You can explain, without hesitating, what's in each YAML file you
      wrote and why every field is there

When all five are true, tell me — we start Stage 2.
