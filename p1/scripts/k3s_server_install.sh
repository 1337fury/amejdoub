#!/bin/bash

# script to install k3s on the server node

set -e

SERVER_IP="192.168.56.110"

echo "Installing k3s server..."

curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 --node-ip $SERVER_IP --tls-san $SERVER_IP --advertise-address $SERVER_IP --flannel-iface enp0s8" sh -

echo "Waiting for k3s service to start..."

COUNT=0
while ! systemctl is-active --quiet k3s
do
    COUNT=$((COUNT+1))
    if [ $COUNT -ge 20 ]
    then
        echo "Error: k3s service did not start"
        exit 1
    fi
    echo "waiting for k3s... attempt $COUNT/20"
    sleep 10
done

echo "k3s service is running"

echo "Waiting for the node to be Ready..."

COUNT=0
while true
do
    STATUS=$(k3s kubectl get nodes)

    # -w matches only the whole word "Ready", so it will not match "NotReady"
    if echo "$STATUS" | grep -qw "Ready"
    then
        break
    fi

    COUNT=$((COUNT+1))
    if [ $COUNT -ge 20 ]
    then
        echo "Error: node never became Ready"
        exit 1
    fi
    echo "waiting for node to be Ready... attempt $COUNT/20"
    sleep 10
done

echo "Node is Ready"

# let other users read the token file (needed by the worker later)
sudo chmod 644 /var/lib/rancher/k3s/server/node-token

echo "Installing kubectl..."

# the k3s installer already created /usr/local/bin/kubectl, but only as a
# symlink to the k3s binary itself, not the real standalone kubectl.
# remove it and install the real one instead.
sudo rm -f /usr/local/bin/kubectl

KUBECTL_VERSION=$(curl -L -s https://dl.k8s.io/release/stable.txt)
curl -LO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
chmod +x kubectl
sudo mv kubectl /usr/local/bin/kubectl

echo "kubectl installed:"
kubectl version --client

# copy the admin kubeconfig so the vagrant user can run kubectl without sudo
sudo mkdir -p /home/vagrant/.kube
sudo cp /etc/rancher/k3s/k3s.yaml /home/vagrant/.kube/config
sudo chown vagrant:vagrant /home/vagrant/.kube/config
sudo chmod 600 /home/vagrant/.kube/config

echo "Server setup done"

# this script runs as root (Vagrant's shell provisioner), not as the
# vagrant user, so plain `kubectl` would look for /root/.kube/config,
# which doesn't exist. Point it at the real kubeconfig explicitly instead.
KUBECONFIG=/etc/rancher/k3s/k3s.yaml kubectl get nodes
