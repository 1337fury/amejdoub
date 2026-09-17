# 🧠 The p2 Mastery Curriculum — Pods, Deployments, Services, Ingress

You said it yourself: you're not here to make things run, you're here to
own the concepts the way a senior does. That means the plan below isn't
"read then build" — it's built entirely around **retrieval, prediction,
breakage, and spaced review**, because those are the techniques with the
strongest evidence behind them for turning "I read about it" into "I can't
forget it." Read §0 once, then work top to bottom.

---

## 0. How this plan is built, and why (read once)

| Technique | What it means here | Why it works |
| :--- | :--- | :--- |
| **Retrieval practice** | Every session has a quiz *before* you're allowed to look anything up | Forcing your brain to generate an answer (even wrong) builds a stronger memory trace than re-reading ever does — this is the single best-evidenced finding in learning science. |
| **Prediction before verification** | Before running any command, you write down what you expect to happen | Committing to a prediction turns "watching output scroll by" into a real test of your mental model — you can't fool yourself about whether you understood it. |
| **Desirable difficulty (deliberate breakage)** | You break configs on purpose and diagnose them, same pattern as [hands_on_walkthrough.md](../hands_on_walkthrough.md) | Struggling to fix something you broke yourself builds *causal* understanding — you learn what a field does by feeling its absence, not by reading its description. |
| **Interleaving** | Session quizzes mix in questions from *earlier* sessions, not just the current topic | Blocked practice (all-Pods-then-all-Services) feels easier but produces shallow, order-dependent memory. Mixing topics forces your brain to actively discriminate between them — closer to what a real defense question feels like. |
| **Spacing** | A short review pass 1 day later, then 3 days later, then right before the defense | Memory strength decays on a curve; a review timed just as you're about to forget resets that curve far more efficiently than cramming. |
| **Teach-back (Feynman technique)** | Each session ends with "explain this out loud/in writing with no jargon" | If you can't explain it simply, you don't actually understand it yet — this surfaces gaps re-reading never would. |
| **Elaborative interrogation** | Every concept gets a "why does this exist" and a link to something you already know (Nginx virtual hosts, load balancers) | New knowledge sticks to existing knowledge — connecting rather than isolating facts is what makes them retrievable later. |

**Your sandbox:** you don't need `p2` built to practice any of this. Your
`p1` server (`abdeel-oS`) is already a fully working K3s API server. Use a
disposable namespace so nothing here touches your real submission:
```bash
vagrant ssh abdeel-oS
kubectl create namespace playground
kubectl config set-context --current --namespace=playground
```
Everything in this plan runs inside `playground`. Reset instantly, any
time, with:
```bash
kubectl delete namespace playground && kubectl create namespace playground
```
This is your entire practice loop — no VM rebuilds, no waiting. Break
things freely.

---

## Session 1 — Pods: the atomic unit

**Concept (30 seconds, full depth in [understanding_p2.md §3](understanding_p2.md)):**
a Pod is one running instance of your app. Nothing manages it, nothing
replaces it if it dies. It's the "physical box," not the "policy."

### Predict, then verify
Before running anything, write down an answer to this: *"If I create a
bare Pod and then delete it, will Kubernetes bring it back?"*
```bash
kubectl run test-pod --image=nginx --restart=Never
kubectl get pods
kubectl delete pod test-pod
kubectl get pods    # was your prediction right?
```

### Explore (encouraged, not required — this is where real intuition comes from)
```bash
kubectl exec -it test-pod -- /bin/sh   # (recreate it first) — poke around inside a live container
kubectl describe pod test-pod           # read every section, don't skim
kubectl get pod test-pod -o yaml        # see the full object K8s actually stores
```
Try deliberately: run a pod with a typo'd image name
(`--image=ngnix-typo`) and read `kubectl describe pod` to find exactly
where it tells you the pull failed. This is what a real broken deployment
looks like in the wild — recognize the symptom now, for free.

### Retrieval quiz (no looking anything up)
1. What happens to a bare Pod's data/state if the container inside it crashes and restarts?
2. What's the actual identifying difference between a Pod and "a container"?
3. Does a Pod have its own IP address? Does that IP survive the Pod being deleted and recreated?

<details><summary>Answers</summary>

1. Depends on `restartPolicy`, but the Pod object itself isn't recreated — only the container inside it restarts in place if the policy allows it.
2. A Pod can hold *one or more* containers that share network/storage — "container" is the runtime unit, "Pod" is Kubernetes' scheduling/networking unit wrapping one or more of them.
3. Yes, every Pod gets its own cluster-internal IP — but no, that IP is not stable. Delete and recreate the same Pod and it very likely gets a *different* IP. (This is the exact fact that makes Session 3's Service necessary.)
</details>

### Teach-back
Say out loud, in one breath, with no jargon: *what is a Pod, and why
doesn't Kubernetes just call it "a container"?*

---

## Session 2 — ReplicaSets & Deployments: the self-healing policy

**Concept:** a Deployment is a standing order — "keep N copies of this pod
spec running, always." A ReplicaSet is the mechanism underneath that
actually counts and replaces pods; you'll almost never touch a
ReplicaSet directly, Deployments manage them for you.

### Predict, then verify
Prediction first: *"If a Deployment manages 3 replicas and I manually
delete one of the pods it created, what happens in the next few
seconds?"*
```bash
kubectl create deployment demo --image=nginx --replicas=3
kubectl get pods -o wide
kubectl delete pod <one-of-the-three-pod-names>
kubectl get pods -o wide -w    # watch it happen live, Ctrl+C when settled
```

### Deliberate breakage
```bash
kubectl scale deployment demo --replicas=0    # predict: what happens to the pods? to the Deployment object itself?
kubectl get deployment demo
kubectl scale deployment demo --replicas=3    # bring it back
```
Then: edit the Deployment's image to something invalid
(`kubectl set image deployment/demo nginx=nginx:this-tag-does-not-exist`)
and watch `kubectl get pods` — note that the *old* pods keep running while
the new ones fail. This is a real, defense-worthy fact about rolling
updates: Kubernetes doesn't kill working pods until replacements are
healthy.

### Retrieval quiz (interleaved — includes a Session 1 question)
1. If you delete a Pod that belongs to a Deployment, who notices and recreates it — the Pod, the Deployment, or the ReplicaSet?
2. From Session 1: does the *new* pod that gets created have the same name and IP as the one you deleted?
3. What field in a Deployment spec controls how many copies run?
4. Why did the old pods keep serving traffic during the bad-image update instead of all getting killed immediately?

<details><summary>Answers</summary>

1. The ReplicaSet (which the Deployment manages on your behalf) — it continuously compares "how many pods matching my selector exist" against `replicas` and creates/deletes to match.
2. No — new name, new IP. Confirms Session 1's finding: Pod identity is disposable, which is exactly why Session 3's Service exists.
3. `spec.replicas`.
4. Kubernetes' default rolling-update strategy only replaces old pods as new ones become `Ready` — a failing new pod just means the rollout stalls, not that your app goes down. This is a real production safety property, not an accident.
</details>

### Teach-back
Explain the *chain of responsibility*: Deployment → ReplicaSet → Pod. What
does each layer actually own?

---

## Session 3 — Services: the stable address

**Concept:** since Pod IPs are disposable (you proved this yourself in
Sessions 1–2), something needs to give callers one address that always
routes to *a* healthy pod. That's a Service.

### Predict, then verify
```bash
kubectl create deployment web --image=nginx --replicas=3
kubectl expose deployment web --port=80 --target-port=80
kubectl get endpoints web     # predict: how many IPs listed here, and do they match your 3 pod IPs?
kubectl get pods -o wide
```
Now the important test — proving load-balancing, which is *exactly* what
the subject requires you to demonstrate for app2's 3 replicas:
```bash
kubectl run curler --image=busybox --restart=Never -it --rm -- sh -c \
  'for i in 1 2 3 4 5 6; do wget -qO- web.playground.svc.cluster.local | grep -i hostname; done'
```
Prediction first: *will every line show the same pod, or different ones?*

### Deliberate breakage
Delete the Service and hit the same DNS name again — predict the error
first, then confirm:
```bash
kubectl delete service web
kubectl run curler2 --image=busybox --restart=Never -it --rm -- wget -qO- web.playground.svc.cluster.local
```
Then recreate the Service but with a deliberately wrong `selector` (one
that matches zero pods) and check `kubectl get endpoints` — an empty
`ENDPOINTS` column with a perfectly fine-looking Service object is one of
the most common real Kubernetes bugs, and now you'll recognize it
instantly instead of staring confused.

### Retrieval quiz (interleaved)
1. What actually determines which Pods a Service sends traffic to?
2. From Session 2: if you scale the Deployment from 3 to 5 replicas, do you need to touch the Service at all?
3. What does an empty `ENDPOINTS` list on an otherwise normal-looking Service tell you?
4. From Session 1: does the Service itself have a stable IP, even though the Pods behind it don't?

<details><summary>Answers</summary>

1. Its **label selector** — the Service continuously watches for any Pod whose labels match, with zero regard for which Deployment/ReplicaSet created them.
2. No — the Service's selector-based matching means new pods are picked up automatically the moment they exist and pass their readiness check.
3. The selector doesn't match any currently-running Pod's labels — a silent, very common misconfiguration (typo in a label key/value being the usual culprit).
4. Yes — that's the Service's entire purpose: a stable `ClusterIP` (and stable DNS name) that survives individual Pods being replaced.
</details>

### Teach-back
Explain, to someone who's never heard the term, why "3 replicas" in the
subject's app2 requirement is meaningless *without* a Service in front of
them.

---

## Session 4 — Ingress + Traefik: host-based routing

**Concept:** a Service gives you one stable address per app — but you
still have 3 separate addresses. Ingress is the single external front
door that reads the `Host` header and picks which Service answers.

### Predict, then verify
Set up two tiny Deployments+Services (`app1`, `app2`) using different
images so responses are visibly distinguishable (e.g.
`hashicorp/http-echo` with different `-text` values, or two nginx pods
each with a different custom `index.html` via a ConfigMap). Then:
```bash
cat <<'EOF' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: demo-ingress
spec:
  rules:
  - host: app1.example.local
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: app1
            port:
              number: 80
  - host: app2.example.local
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: app2
            port:
              number: 80
EOF
kubectl get ingress
```
Prediction first: *what will `curl -H "Host: app1.example.local"
192.168.56.110` return? What about a Host that matches neither rule?*
```bash
curl -H "Host: app1.example.local" 192.168.56.110
curl -H "Host: app2.example.local" 192.168.56.110
curl -H "Host: nonsense.local" 192.168.56.110       # predict this one carefully — it's the "app3 default" case
```

### Deliberate breakage (this is the one worth doing slowly)
Try each of these one at a time, predicting the failure mode before you run it:
- Point the Ingress rule's `service.name` at a Service that doesn't exist — what does `kubectl describe ingress` say?
- Point `port.number` at the wrong port — what's the actual symptom (hint: it's different from a wrong service name)?
- Remove the `host:` field entirely from one rule — what happens to requests with *any* Host header now?

### Retrieval quiz (fully interleaved — draws on all 4 sessions)
1. What component is physically doing the routing when a request hits the Ingress?
2. From Session 3: does the Ingress talk to Pods directly, or does it go through the Service?
3. What HTTP concept is the entire Host-based routing mechanism built on?
4. From Session 2: if you scale app2's Deployment while the Ingress is live, do you need to change the Ingress at all?
5. What does the subject's "no matching Host" default-to-app3 behavior correspond to in Ingress rule terms?

<details><summary>Answers</summary>

1. Traefik, K3s's bundled Ingress Controller — the Ingress *resource* is just a declared rule; Traefik is the running proxy that actually reads it and forwards traffic.
2. Through the Service — Ingress rules point at a Service name/port, never at Pods directly, which is exactly why it doesn't care how many replicas exist behind it.
3. The `Host` request header — the same underlying mechanism as classic Apache/Nginx name-based virtual hosting.
4. No — same reasoning as Session 3's answer 2, one layer further removed.
5. A rule with no `host:` field (or a Service set as the Ingress's default backend) — it matches whatever didn't match a more specific host rule.
</details>

### Teach-back
Draw (on paper or in text) the full request path from `curl -H "Host:
app2.com" 192.168.56.110` to the actual container that answers, naming
every component the request passes through.

---

## Session 5 — Full interleaving + closed-book capstone

Do this only after Sessions 1–4 are done and you've slept at least once.

### Mixed retrieval (all previous questions, shuffled, no section headers to cue you)
Re-answer, from memory, one question pulled from each of Sessions 1–4
above — but don't read them in order, jump around. If any one takes more
than a few seconds to answer confidently, that's your signal to redo that
session's lab, not just re-read the answer.

### The capstone — closed book, timed
Reset your sandbox namespace. With **no docs open**, from a blank
terminal, build from memory:
- 3 Deployments (one with 3 replicas)
- 3 matching Services
- 1 Ingress routing by Host header, with a working default case

Time yourself. Then — and only then — compare against
[understanding_p2.md](understanding_p2.md)'s checklist. Anything you
couldn't produce from memory is exactly what you actually still need to
study, not a guess.

### Spacing schedule for the defense
- **+1 day:** redo the Session 5 mixed retrieval quiz only (5 minutes).
- **+3 days:** redo the full capstone build, timed again — you should be noticeably faster.
- **Night before defense:** skim [important_notes.md](../notes/important_notes.md) and redo the mixed retrieval quiz once more.

---

## After this: building the real `p2`

Once the capstone build feels boringly easy — no hesitation, no
look-ups — that's the actual signal you're ready, not a calendar date.
At that point we design and write the real `p2/` manifests together, and
it should feel like a formality, not new territory.
