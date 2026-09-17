# 🛝 Stage 1 Playground — Imperative → Declarative

Everything in [learning_plan.md](../learning_plan.md) Sessions 1–3 used
**imperative** commands: `kubectl run`, `kubectl create deployment`,
`kubectl expose`. Those are great for fast experiments, but the actual
`p2/confs/` submission needs **declarative YAML files** applied with
`kubectl apply -f`. That's a real gap worth closing deliberately before
Stage 1's real build — do these reps in your `playground` namespace first.

---

## Rep 1 — same object, two different ways

Do this side by side and actually compare, don't just skim:
```bash
# imperative — fires immediately
kubectl create deployment rep1 --image=nginx --replicas=2

# what would the equivalent declarative file have looked like?
kubectl get deployment rep1 -o yaml > rep1-actual.yaml
```
Now look at `rep1-actual.yaml`. It's full of fields you never typed —
`status`, `resourceVersion`, `uid`, timestamps. **Question to answer
yourself:** if you were to reapply this exact file with `kubectl apply
-f`, would those extra fields cause a problem? Try it and find out:
```bash
kubectl delete deployment rep1
kubectl apply -f rep1-actual.yaml
kubectl get deployment rep1
```

---

## Rep 2 — the idempotency test

This is the single most important behavioral difference between
`create` and `apply`, and it's exactly why the subject/real-world
Kubernetes work always uses `apply`:
```bash
kubectl create deployment rep2 --image=nginx
kubectl create deployment rep2 --image=nginx    # run it again — what happens?
```
```bash
kubectl delete deployment rep2

cat <<'EOF' > rep2.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: rep2
spec:
  replicas: 1
  selector:
    matchLabels:
      app: rep2
  template:
    metadata:
      labels:
        app: rep2
    spec:
      containers:
      - name: nginx
        image: nginx
EOF

kubectl apply -f rep2.yaml
kubectl apply -f rep2.yaml    # run it again — same behavior as `create` twice, or different?
```
Write down, in your own words, why `apply` is what you want for a file
you'll be reapplying throughout a defense demo.

---

## Rep 3 — `kubectl diff`, your pre-flight check

Change `replicas: 1` to `replicas: 2` in `rep2.yaml` but **don't apply
yet**:
```bash
kubectl diff -f rep2.yaml
```
This shows you exactly what *would* change without changing anything.
Get in the habit of running `diff` before `apply` on anything you're not
100% sure about — especially useful live, in front of evaluators, so you
never apply something blind.

---

## Rep 4 — self-serve the schema instead of guessing

You'll hit fields you don't remember the exact name/nesting for constantly.
Practice using the cluster's own docs instead of guessing or searching:
```bash
kubectl explain deployment.spec
kubectl explain deployment.spec.template.spec.containers
kubectl explain service.spec.selector
kubectl explain configmap
```
Pick any field you're unsure about while building Stage 1 for real and
run `kubectl explain` on it before asking anyone else.

---

## Rep 5 — reintroduce the Session 3 Service bug, but hand-written

Write a Service YAML by hand with a selector that deliberately doesn't
match any Pod's labels:
```yaml
apiVersion: v1
kind: Service
metadata:
  name: rep5-broken
spec:
  selector:
    app: this-matches-nothing
  ports:
  - port: 80
    targetPort: 80
```
```bash
kubectl apply -f -   # paste the YAML above, or save to a file first
kubectl get endpoints rep5-broken
```
Empty `ENDPOINTS`, perfectly normal-looking `Service` object — this is
the exact bug shape to watch for the moment you start hand-writing app1's
real Service in Stage 1.

---

## Clean up

```bash
kubectl delete deployment rep1 rep2
kubectl delete service rep5-broken
```
Once these five reps feel natural, go start
[Stage 1's real guide](guide.md).
