#!/bin/bash

# script to install docker, kubectl and k3d on the VM

set -e

echo "Installing basic packages..."
sudo apt-get update
sudo apt-get install -y curl git ca-certificates

if ! command -v docker > /dev/null
then
    echo "Installing docker..."
    curl -fsSL https://get.docker.com | sudo sh
fi

# to use docker without sudo
sudo usermod -aG docker $USER

if ! command -v kubectl > /dev/null
then
    echo "Installing kubectl..."
    KUBECTL_VERSION=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
    curl -fLO "https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/amd64/kubectl"
    chmod +x kubectl
    sudo mv kubectl /usr/local/bin/kubectl
fi

if ! command -v k3d > /dev/null
then
    echo "Installing k3d..."
    curl -fsSL https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
fi

echo "Installed versions:"
docker --version
kubectl version --client
k3d version

echo "Done. Log out and log in again, then run setup.sh"
