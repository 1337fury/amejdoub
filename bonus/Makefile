# Adds GitLab to the cluster of p3. If there is no cluster yet, builds p3 first.
#
# make            build p3 if needed, install GitLab and connect Argo CD to it
# make status     show GitLab, Argo CD and the app
# make test       call the app
# make password   show the addresses, users and passwords of GitLab and Argo CD
# make clean      delete the cluster (p3 included)

all: p3 setup

# if the cluster does not exist, run "make" in p3
p3:
	@sg docker -c "k3d cluster get iot-p3" > /dev/null 2>&1 || $(MAKE) -C ../p3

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

.PHONY: all p3 setup status test password clean
