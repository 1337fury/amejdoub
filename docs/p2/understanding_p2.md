# 🎯 Mastering Part 2: K3s + Three Apps Behind an Ingress

Goal: after this doc you should be able to explain, from memory, *what*
Part 2 is asking for and *why* each requirement exists — not just recite
the checklist. We'll build the mental model piece by piece, the same way
we did for [vir_switch.md](../concepts/vir_switch.md) and
[k3s_scripts.md](../concepts/k3s_scripts.md).

This is understanding only — no manifests are written yet. Read this,
then we design the actual implementation together.

---

## 1. What changed from Part 1, and why

Part 1 was about **forming a cluster** — two machines, a join token, a
server and a worker becoming one logical unit. Part 2 throws that away
almost entirely: **one VM, one K3s node, no worker.** That's not
laziness in the subject — it's deliberate scoping. Part 1 tested "can you
join a node to a cluster." Part 2 tests a completely different skill:
**"can you run multiple applications on a cluster and route traffic to the
right one."** Mixing both concerns into one exercise would make it harder
to tell, when something breaks, which skill you're actually missing. So
Part 2 hands you a single, already-simple node and asks you to focus
entirely on workloads and routing.

Concretely, Part 2 needs:
- **1 VM**, latest stable distro, hostname = `<your login>S` (same
  convention as Part 1's server).
- **K3s installed in server mode only** — no agent, no second machine.
- **Same static IP as before:** `192.168.56.110`.
- **3 web applications**, your choice of what they actually are.
- **Traffic routed by the `Host` header** the client sends: `app1.com` →
  app1, `app2.com` → app2, anything else → app3 (the default).
- **App2 specifically must run 3 replicas.**

---

## 2. The core idea: one IP, three different websites

This is the single concept the whole part is built around, so get it
solid first. Normally, one IP address = one running service. But if you've
ever used cheap shared web hosting, you've seen the trick that makes
`192.168.56.110` serve **three different applications** depending on
nothing but a text field in the HTTP request:

```
GET / HTTP/1.1
Host: app1.com
```
vs.
```
GET / HTTP/1.1
Host: app2.com
```

Both requests can hit the *exact same IP and port* — the `Host:` header
inside the request is what a smart proxy in front reads to decide which
backend actually answers. This is called **name-based virtual hosting**,
and it's exactly what Apache/Nginx "virtual hosts" or "server blocks" do
on a traditional web server. Kubernetes has its own version of this
concept, and it's called an **Ingress**.

---

## 3. The building blocks you'll actually need

Four different Kubernetes concepts, each solving a different piece of
the puzzle:

| Concept | Job | Analogy |
| :--- | :--- | :--- |
| **Pod** | The actual running container(s) for one instance of an app | one physical web server box |
| **Deployment** | Declares "I want N copies of this pod running, keep it that way" | the policy that says "always keep 3 boxes running app2" |
| **Service** | A stable internal address that load-balances across all the pod copies a Deployment creates | the internal switchboard number that always reaches *a* healthy box, whichever one |
| **Ingress** | The single external entry point that reads the `Host` header and decides *which Service* gets the request | the receptionist reading the visitor's name badge and pointing them to the right department |

The flow for one incoming request looks like this:

```
client request, Host: app2.com
        │
        ▼
   Ingress Controller (Traefik, already bundled in K3s)
        │  reads the Host header, matches it against your Ingress rules
        ▼
   Service "app2"
        │  picks one healthy pod out of the 3 replicas, round-robin style
        ▼
   one of the 3 app2 Pods
```

**Why you need all four layers, not just "a pod":** if you only had Pods,
there'd be no stable address to send traffic to (pods get replaced and
get new internal IPs constantly). If you only had a Deployment+Service,
you'd have 3 stable internal addresses (`app1`, `app2`, `app3`) but no
single external entry point that picks between them based on the `Host`
header — you'd need 3 different IPs or 3 different ports instead, which
breaks the "one IP, everything routed by hostname" requirement.

---

## 4. K3s already gives you the Ingress Controller for free

An Ingress **resource** (the YAML rule saying "route `app1.com` → service
`app1`") is useless without something actually *implementing* those
rules — that's the **Ingress Controller**, a real running proxy that
watches for Ingress resources and configures itself accordingly.

K3s ships with **Traefik** pre-installed as its default Ingress
Controller (you may recall
`Writing manifest: /var/lib/rancher/k3s/server/manifests/traefik.yaml`
scrolling by during the Part 1 server install — see
[k3s_scripts.md §2](../concepts/k3s_scripts.md)). This means you don't
install or configure an Ingress Controller yourselves for this part —
it's already running the moment K3s server starts. You only need to write
the **Ingress resource** (the routing rules), and Traefik picks it up
automatically.

---

## 5. Why app2 needs 3 replicas specifically

This isn't arbitrary — it's there to prove your Service is doing its job
as a load balancer, not just a single-pod alias. With 3 replicas behind
one Service, repeated requests to `app2.com` should be answered by
*different* pods over time (you can prove this the same way the
subject's own screenshot does — the response includes which `pod:` and
`node:` answered). If you only ever see the same pod name, your Service
isn't actually balancing across replicas — something's misconfigured.

---

## 6. How you'll actually test this without owning `app1.com`/`app2.com`

You obviously don't control real DNS for `app1.com`. Two ways to fake it,
both shown across the subject's own screenshots:

1. **`curl` with an explicit `Host` header**, no DNS involved at all:
   ```bash
   curl -H "Host: app1.com" 192.168.56.110
   curl -H "Host: app2.com" 192.168.56.110
   curl 192.168.56.110              # no Host override → falls through to app3 (default)
   ```
2. **Editing `/etc/hosts`** on your host machine so a browser can visit
   `http://app1.com` directly:
   ```
   192.168.56.110  app1.com
   192.168.56.110  app2.com
   ```
   This is what makes the subject's browser screenshots (typing
   `app1.com` into the address bar) work — the browser resolves the
   hostname locally via `/etc/hosts` instead of asking a real DNS server,
   but still sends `Host: app1.com` in the actual HTTP request, which is
   all the Ingress cares about.

---

## 7. The one thing the subject deliberately hides from you

> *"The Ingress is not displayed here on purpose. You will have to show
> it to your evaluators during your defense."*

Every other config in the subject's Part 2 walkthrough is visible in
screenshots except the actual Ingress YAML. That's intentional — they
want to see that *you* can write Host-based routing rules from
understanding, not copy them from the PDF. This doc exists precisely so
that when we do write it together, you can explain every line of it
without hesitating.

---

## 8. Requirements checklist (what "done" looks like)

- [ ] 1 VM, hostname `<login>S`, IP `192.168.56.110`, K3s server mode only
- [ ] 3 Deployments (app1, app2, app3), each with its own Service
- [ ] app2's Deployment set to `replicas: 3`
- [ ] One Ingress resource with host-based rules: `app1.com` → app1,
      `app2.com` → app2, no match / default → app3
- [ ] Verified via `curl -H "Host: ..."` for all three cases, including
      the no-header default case
- [ ] Able to explain the Ingress resource line-by-line at defense,
      since the subject won't show you a reference version

---

## 9. Test yourself

1. Why does Part 2 use only one VM when Part 1 used two?
2. What's the actual difference in *job* between a Service and an
   Ingress — why can't one replace the other here?
3. If `curl -H "Host: app2.com" 192.168.56.110` always returns the exact
   same `pod:` name, what does that tell you is (or isn't) working
   correctly?
4. What component is actually reading your Ingress resource and doing
   the routing — and did you have to install it?

<details>
<summary>Answers</summary>

1. Part 1 is about the *mechanics of joining a cluster* (token exchange,
   server/agent roles); Part 2 is about *running and routing workloads*.
   Splitting them keeps each part testing one skill at a time.
2. A Service gives one stable internal address that load-balances across
   a group of pods (all belonging to the *same* app). An Ingress sits in
   front of *multiple different Services* and decides, per-request, which
   one to send traffic to based on the Host header (or path). A Service
   alone can't discriminate between `app1.com` and `app2.com` traffic —
   it only knows about its own pods.
3. It means the Service isn't actually load-balancing across the 3
   replicas — either the replicas aren't really running/healthy, or
   something is pinning requests to one pod (e.g. only one replica is
   `Ready`, or you're hitting a pod's IP directly instead of the Service).
4. Traefik, K3s's bundled default Ingress Controller — you didn't have to
   install it yourself, it's already running as part of a standard K3s
   server install (see §4).

</details>
