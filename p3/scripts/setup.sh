#!/bin/bash

# Creates the cluster, installs Argo CD and deploys the app.
# Run install.sh first. To run this again, delete the cluster first: make clean

# stop at the first error
set -e

# go to the p3 folder, so the script works from anywhere
cd "$(dirname "$0")/.."

CLUSTER=iot-p3
ARGOCD_URL=https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

echo "[1/5] Creating the cluster..."
# port 8888 of the VM goes to port 8888 of the cluster
k3d cluster create $CLUSTER -p "8888:8888@loadbalancer"
kubectl create namespace argocd
kubectl create namespace dev

echo "[2/5] Installing Argo CD..."
# --server-side: the Argo CD files are too big for a normal apply
kubectl apply -n argocd --server-side --force-conflicts -f $ARGOCD_URL

echo "[3/5] Making Argo CD check GitHub every 20 seconds..."
kubectl patch configmap argocd-cm -n argocd --type merge --patch-file confs/argocd-cm.yaml
# the controller reads this setting only when it starts
kubectl rollout restart statefulset/argocd-application-controller -n argocd
# the repo-server remembers GitHub's last answer. It must forget it before
# the next check (10s < 20s), or every second check sees the old answer
kubectl set env deployment/argocd-repo-server -n argocd ARGOCD_RECONCILIATION_TIMEOUT=10s

echo "[4/5] Waiting for Argo CD, this can take a few minutes..."
kubectl rollout status deployment -n argocd --timeout=600s
kubectl rollout status statefulset -n argocd --timeout=600s

echo "[5/5] Deploying the app..."
# we only give Argo CD the address of our GitHub repo, it deploys the rest
kubectl apply -f confs/application.yaml

echo "Setup done"
echo "App:     make test   (http://localhost:8888/, ready in about a minute)"
echo "Argo CD: make ui     (https://localhost:8080, user: admin)"
