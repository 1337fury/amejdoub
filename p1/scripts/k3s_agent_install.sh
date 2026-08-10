#!/bin/bash

# script to install k3s on the worker node (agent mode)

set -e

SERVER_IP="192.168.56.110"
WORKER_IP="192.168.56.111"
SSH_KEY="/vagrant/.vagrant/machines/abdeel-oS/virtualbox/private_key"

echo "Waiting 30 seconds for the server to finish starting..."
sleep 30

echo "Checking SSH connection to the server..."

COUNT=0
while ! ssh -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i $SSH_KEY vagrant@$SERVER_IP "exit"
do
    COUNT=$((COUNT+1))
    if [ $COUNT -ge 20 ]
    then
        echo "Error: could not SSH into the server"
        exit 1
    fi
    echo "waiting for SSH... attempt $COUNT/20"
    sleep 10
done

echo "SSH connection OK"

echo "Getting the node token from the server..."
NODE_TOKEN=$(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i $SSH_KEY vagrant@$SERVER_IP "sudo cat /var/lib/rancher/k3s/server/node-token")

echo "Installing k3s agent..."
curl -sfL https://get.k3s.io | K3S_URL="https://$SERVER_IP:6443" K3S_TOKEN="$NODE_TOKEN" INSTALL_K3S_EXEC="--node-ip $WORKER_IP --flannel-iface enp0s8" sh -

echo "Waiting for k3s-agent service to start..."

COUNT=0
while ! systemctl is-active --quiet k3s-agent
do
    COUNT=$((COUNT+1))
    if [ $COUNT -ge 20 ]
    then
        echo "Error: k3s-agent service did not start"
        exit 1
    fi
    echo "waiting for k3s-agent... attempt $COUNT/20"
    sleep 10
done

echo "Agent setup done, this node joined the cluster"
