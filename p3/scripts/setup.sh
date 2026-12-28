#!/bin/bash

# script to create the k3d cluster, install Argo CD and deploy the app

set -e

# go to the p3 folder, so the script works from anywhere
cd "$(dirname "$0")/.."

echo "Creating the cluster..."
# port 8888 of the VM goes to port 8888 of the cluster
k3d cluster create iot-p3 -p "8888:8888@loadbalancer"

echo "Creating the namespaces..."
kubectl create namespace argocd
kubectl create namespace dev

echo "Installing Argo CD..."
# --server-side because the Argo CD CRDs are too big for a normal apply
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# check github every 20 seconds
kubectl patch configmap argocd-cm -n argocd --type merge -p '{"data":{"timeout.reconciliation":"20s","timeout.reconciliation.jitter":"0s"}}'
# restart them to read the new config
kubectl rollout restart deployment/argocd-repo-server statefulset/argocd-application-controller -n argocd

echo "Waiting for Argo CD, this can take a few minutes..."
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=600s
kubectl rollout status statefulset/argocd-application-controller -n argocd --timeout=600s

echo "Deploying the app..."
kubectl apply -f confs/application.yaml

PASSWORD=$(kubectl get secret argocd-initial-admin-secret -n argocd -o jsonpath='{.data.password}' | base64 -d)

echo "Setup done"
echo "App: curl http://localhost:8888/"
echo "Argo CD: kubectl port-forward -n argocd svc/argocd-server 8080:443"
echo "Then open https://localhost:8080 (user: admin, password: $PASSWORD)"
