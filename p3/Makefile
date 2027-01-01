# "sg docker" uses the docker group right away, without logging out after install

all: install setup

install:
	bash scripts/install.sh

setup:
	sg docker -c "bash scripts/setup.sh"

status:
	kubectl get nodes
	kubectl get applications -n argocd
	kubectl get pods -n dev

test:
	@curl -s http://localhost:8888/; echo

password:
	@kubectl get secret argocd-initial-admin-secret -n argocd -o jsonpath='{.data.password}' | base64 -d; echo

# open https://localhost:8080 (user: admin), Ctrl+C to stop
ui: password
	kubectl port-forward -n argocd svc/argocd-server 8080:443

clean:
	sg docker -c "k3d cluster delete iot-p3"

re: clean setup

.PHONY: all install setup status test password ui clean re
