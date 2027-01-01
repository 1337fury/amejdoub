#!/bin/bash

# Installs the tools on the VM: Docker, kubectl and k3d.
# A tool that is already installed is skipped.

# stop at the first error
set -e

echo "[1/4] Installing basic packages..."
sudo apt-get update
sudo apt-get install -y curl git ca-certificates

echo "[2/4] Installing Docker..."
if ! command -v docker > /dev/null
then
    curl -fsSL https://get.docker.com | sudo sh
fi
# allow this user to run docker without sudo
sudo usermod -aG docker $USER

echo "[3/4] Installing kubectl..."
if ! command -v kubectl > /dev/null
then
    VERSION=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
    curl -fLO "https://dl.k8s.io/release/$VERSION/bin/linux/amd64/kubectl"
    chmod +x kubectl
    sudo mv kubectl /usr/local/bin/kubectl
fi

echo "[4/4] Installing k3d..."
if ! command -v k3d > /dev/null
then
    curl -fsSL https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
fi

echo "Installed versions:"
docker --version
kubectl version --client
k3d version

echo "Done. Next step: make setup"
