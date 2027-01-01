# The bonus explained: GitLab in the cluster

In part 3, Argo CD reads the app from **GitHub**. In the bonus, it reads the
app from **our own GitLab**, which runs inside the same cluster. Everything
else stays the same.

~~~text
p3:     git push → GitHub (internet)     → Argo CD → namespace dev → localhost:8888
bonus:  git push → GitLab (our cluster)  → Argo CD → namespace dev → localhost:8888
~~~

---

## 1. What the subject asks, and where it is

| Subject | Our answer |
| --- | --- |
| Latest version of GitLab | official image `gitlab/gitlab-ce:latest` (19.7.0 when tested) |
| GitLab runs locally | one pod in our k3d cluster |
| Configure GitLab to work with the cluster | Argo CD has the GitLab address and login |
| A namespace named `gitlab` | created by `setup.sh` |
| Everything from part 3 works with GitLab | v1 → v2 by a commit in GitLab, same app, same URL |
| A folder named `bonus` | `bonus/`, with `scripts/` and `confs/` |

---

## 2. How to run it

Part 3 must be running first, because the bonus adds GitLab to its cluster:

~~~bash
cd p3 && make
cd ../bonus && make
~~~

| Address | What | Login |
| --- | --- | --- |
| `http://localhost:8090` | GitLab | `root`, password from `make password` in `bonus/` |
| `http://localhost:8888` | the app | none |
| `https://localhost:8080` | Argo CD, after `make ui` in `p3/` | `admin`, password printed by `make ui` |

Start `make ui` **after** the bonus `make` (section 7 says why).

---

## 3. The files

| File | Role |
| --- | --- |
| `Makefile` | short commands: `make`, `status`, `test`, `password`, `clean` |
| `scripts/setup.sh` | does the whole installation, in 5 steps |
| `confs/gitlab.yaml` | GitLab: its disk, its pod, its service |
| `confs/application.yaml` | tells Argo CD to read GitLab instead of GitHub |
| `confs/app/` | the app (v1), pushed to GitLab by `setup.sh` |

---

## 4. What `setup.sh` does, step by step

### Step 1: open port 8090

~~~bash
k3d cluster edit iot-p3 --port-add "8090:8090@loadbalancer"
~~~

The cluster lives inside Docker containers, so its ports are closed to the
machine by default. Part 3 opened 8888 for the app. This opens 8090 for
GitLab. k3d replaces its load balancer container to do it; the rest of the
cluster keeps running.

### Step 2: install GitLab

It creates the namespace `gitlab`, makes a random password, stores it in a
Kubernetes Secret, then applies `confs/gitlab.yaml`. The password is never
written in Git.

### Step 3: wait

GitLab is big: a web server, a PostgreSQL database, Redis, a Git server and
more, all started together. The script waits until the login page answers.

### Step 4: push the app

The script makes a small Git repository with the folder `app/` and pushes it
to `root/playground`. We never create that project by hand: GitLab creates it
at the first push, and makes it **private**.

### Step 5: connect Argo CD

Two things are needed:

1. **The login.** The project is private, so Argo CD needs a user and a
   password. They go in a Secret in the namespace `argocd`. Argo CD finds it
   thanks to the label `argocd.argoproj.io/secret-type=repository`.
2. **The address.** `confs/application.yaml` has the same name as the
   Application of part 3 (`playground`). So applying it does not add a second
   app, it changes where the existing one is read from.

---

## 5. `gitlab.yaml` explained

It holds three objects.

**PersistentVolumeClaim (the disk).** Without it, GitLab loses its projects
and users each time its pod is recreated. Two folders are kept:
`/etc/gitlab` (settings and encryption keys) and `/var/opt/gitlab` (data).

**Deployment (the pod).** The important lines:

| Line | Why |
| --- | --- |
| `image: gitlab/gitlab-ce:latest` | latest official version, Community Edition (free) |
| `imagePullPolicy: IfNotPresent` | do not download it again at each restart |
| `GITLAB_ROOT_PASSWORD` | password of `root`, used only at the very first start |
| `external_url` | the address of GitLab, which also sets its port to 8090 |
| `puma`, `sidekiq`, `prometheus_monitoring` | fewer workers and no monitoring, to use less memory |
| `readinessProbe` | the pod is "ready" only when the login page answers |

**Service (the door).** Type `LoadBalancer` on port 8090, like the app on 8888.

---

## 6. Why two addresses for the same GitLab?

| Who | Address |
| --- | --- |
| You, in the browser or with `git` | `http://localhost:8090` |
| Argo CD, inside the cluster | `http://gitlab.gitlab.svc:8090` |

For Argo CD, `localhost` means its own pod, so it would not find GitLab there.
It uses the internal DNS name of Kubernetes: `<service>.<namespace>.svc`. Our
service and our namespace are both called `gitlab`, so the word appears twice.

---

## 7. What happened when we tested it

Tested on 2027-01-01, on our computer.

**First test, on a throwaway cluster** (part 3 and the bonus from zero):

- The full setup took about 7 min 30, downloads included.
- After a `git push` of v2, the app was on v2 in 24 seconds.
- We stopped and started the cluster. GitLab was back in about 2 minutes with
  its project, and a new push still deployed in 23 seconds.
- The whole cluster used about 4.7 GB of memory. Give the VM 8 GB.

**Second test, on the real `iot-p3` cluster, in the browser:**

- `make` took 5 min 50.
- Sign in as `root` worked, and the `playground` project was there.
- We changed `v1` to `v2` in GitLab's editor and committed. The app was on v2
  after 22 seconds, and the browser showed it on `localhost:8888`.

**Two things we noticed:**

- **The Argo CD page on 8080 stopped.** Something was listening on 8080 before
  the test, most likely `make ui`, and was not there after. Adding or removing
  a port replaces the k3d load balancer, and `kubectl` also goes through it.
  So start `make ui` after the bonus `make`.
- **One empty answer during the update.** One request failed just as v1 became
  v2, and the next one worked. The likely reason: the app has no
  `readinessProbe`, so Kubernetes can send traffic to the new pod a moment too
  early. Refresh the page if it happens.

**After the tests** we removed GitLab and pointed Argo CD back to GitHub, so
the bonus is **not installed** right now. Run `make` in `bonus/` to get it back.

**Not tested:** a completely fresh VM.

---

## 8. The demo for the defense

1. Show that the app is on v1:

   ~~~bash
   make test
   ~~~

2. Open `http://localhost:8090`, sign in, and open the project `playground`.
3. Open `app/deployment.yaml` and click **Edit**.
4. Change `wil42/playground:v1` to `wil42/playground:v2`, then **Commit changes**.
5. Wait about 20 to 30 seconds, then show v2:

   ~~~bash
   make test
   make status
   ~~~

The same with `git` (it asks for the user and the password):

~~~bash
git clone http://localhost:8090/root/playground.git
cd playground
sed -i 's/playground:v1/playground:v2/' app/deployment.yaml
git commit -am "v2"
git push
~~~

To prove that Argo CD really reads GitLab:

~~~bash
kubectl get application playground -n argocd -o jsonpath='{.spec.source.repoURL}'
~~~

---

## 9. How to remove it

**Everything, part 3 included:** `make clean` in `bonus/`. It deletes the whole
cluster, so run `make` in `p3/` before the bonus again.

**Only GitLab, and keep part 3.** From the root of the repository:

~~~bash
kubectl apply -f p3/confs/application.yaml
kubectl delete secret gitlab-repo -n argocd
kubectl delete namespace gitlab
k3d cluster edit iot-p3 --port-delete "8090:8090@loadbalancer"
~~~

The first line points Argo CD back to GitHub. Deleting the namespace also
deletes the GitLab disk and everything in it.

---

## 10. If something goes wrong

| Problem | What to do |
| --- | --- |
| `namespaces "gitlab" already exists` | `setup.sh` already ran. Remove GitLab (section 9), then run `make` again |
| The script waits a long time at step 3 | `kubectl get pods -n gitlab`, then `kubectl describe pod -n gitlab`. First start is slow |
| The pod restarts again and again | probably not enough memory, give the VM 8 GB |
| `localhost:8090` does not answer | wait until the pod is `1/1` in `make status` |
| The app does not change | `make status`, then check that the commit is on the branch `main` |

---

## 11. Questions the evaluator may ask

**Why not Helm?** The subject allows it but does not require it. The Helm chart
splits GitLab into many pods. One official image does the same job for a lab,
and we can explain every line.

**Is this good for production?** No. One pod, plain HTTP, and Argo CD logs in
as `root`. In production: several pods, HTTPS, and a read-only token.

**Why is the project private?** GitLab does that when a push creates the
project. It also shows that Argo CD can read a private repository.

**How does Argo CD know there is a new commit?** It asks GitLab every 20
seconds. That setting comes from part 3 (`p3/confs/argocd-cm.yaml`).

**Does the bonus still need the internet?** Yes, to download the images. But
the source of the app, which Argo CD follows, is local.

**What happens if GitLab stops?** The app keeps running. Argo CD just cannot
see new commits until GitLab is back.
