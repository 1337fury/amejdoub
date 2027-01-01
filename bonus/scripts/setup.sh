#!/bin/bash

# Adds GitLab to the cluster of p3, and makes Argo CD read it instead of GitHub.
# Needs the cluster of p3: "make" builds it first if it is missing.

# stop at the first error
set -e

# go to the bonus folder, so the script works from anywhere
cd "$(dirname "$0")/.."

CLUSTER=iot-p3

# already installed: stop here, opening the same ports twice breaks the cluster
if kubectl get namespace gitlab > /dev/null 2>&1
then
    echo "GitLab is already in the cluster, nothing to do."
    echo "To start over: make clean, then make"
    exit 0
fi

echo "[1/5] Opening the ports: 8090 for GitLab, 8091 for Argo CD..."
k3d cluster edit $CLUSTER --port-add "8090:8090@loadbalancer" --port-add "8091:8091@loadbalancer"
kubectl apply -n argocd -f confs/argocd.yaml

echo "[2/5] Installing GitLab..."
kubectl create namespace gitlab
PASSWORD=$(openssl rand -hex 16)
kubectl create secret generic gitlab-root-password -n gitlab --from-literal=password=$PASSWORD
kubectl apply -n gitlab -f confs/gitlab.yaml

echo "[3/5] Waiting for GitLab, this can take 10 minutes..."
kubectl wait deployment/gitlab -n gitlab --for=condition=Available --timeout=30m

echo "[4/5] Pushing the app to GitLab..."
# GitLab creates the project "playground" by itself at the first push
REPO=$(mktemp -d)
cp -r confs/app $REPO
git -C $REPO init -q -b main
git -C $REPO add .
git -C $REPO -c user.name=root -c user.email=root@localhost commit -q -m "app v1"
git -C $REPO push http://root:$PASSWORD@localhost:8090/root/playground.git main
rm -rf $REPO

echo "[5/5] Connecting Argo CD to GitLab..."
# the project is private, so Argo CD needs the login.
# Argo CD finds this secret thanks to its label
kubectl create secret generic gitlab-repo -n argocd \
    --from-literal=type=git \
    --from-literal=url=http://gitlab.gitlab.svc:8090/root/playground.git \
    --from-literal=username=root \
    --from-literal=password=$PASSWORD
kubectl label secret gitlab-repo -n argocd argocd.argoproj.io/secret-type=repository
kubectl apply -f confs/application.yaml

echo "Setup done"
echo "GitLab:    http://localhost:8090/"
echo "Argo CD:   https://localhost:8091/"
echo "App:       http://localhost:8888/"
echo "Passwords: make password"
