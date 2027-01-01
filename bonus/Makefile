# Run p3 first (cd ../p3 && make), the bonus adds GitLab to its cluster.
#
# make            install GitLab and connect Argo CD to it
# make status     show GitLab, Argo CD and the app
# make test       call the app
# make password   show the addresses, users and passwords of GitLab and Argo CD
# make clean      delete the cluster (p3 included)

all: setup

# "sg docker" uses the docker group right away, without logging out after install
setup:
	sg docker -c "bash scripts/setup.sh"

status:
	kubectl get pods -n gitlab
	kubectl get applications -n argocd
	kubectl get pods -n dev

test:
	@curl -s http://localhost:8888/; echo

password:
	@echo "GitLab:  http://localhost:8090   user: root"
	@kubectl get secret gitlab-root-password -n gitlab -o jsonpath='{.data.password}' | base64 -d; echo
	@echo "Argo CD: https://localhost:8091  user: admin"
	@kubectl get secret argocd-initial-admin-secret -n argocd -o jsonpath='{.data.password}' | base64 -d; echo

clean:
	sg docker -c "k3d cluster delete iot-p3"

.PHONY: all setup status test password clean
