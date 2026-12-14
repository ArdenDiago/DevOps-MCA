#!/usr/bin/env bash
# Jenkins CI/CD for the app. Run after ./lab.sh start.
#   q2a/jenkins.sh up     start Jenkins, a local registry and the pipeline job
#   q2a/jenkins.sh push   commit the current files; Jenkins notices and runs the pipeline
#   q2a/jenkins.sh down   stop Jenkins and the registry
# Publish to Docker Hub instead of the local registry:  DOCKERHUB_TOKEN=... q2a/jenkins.sh up
# Build from GitHub instead of the local repository:    GIT_URL=https://... q2a/jenkins.sh up
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=$PWD/q2a/.work

push() {
  local clone=$WORK/clone
  if [[ ! -d $WORK/repo.git ]]; then
    mkdir -p "$WORK"
    git init -q --bare -b main "$WORK/repo.git"
    git clone -q "$WORK/repo.git" "$clone" 2>/dev/null
  fi
  git ls-files -co --exclude-standard | grep -vE '^(outputs/|DOCS)' | while read -r f; do
    [[ -f $f ]] || continue
    mkdir -p "$clone/$(dirname "$f")"
    cp "$f" "$clone/$f"
  done
  git -C "$clone" add -A
  git -C "$clone" commit -q --allow-empty -m "${1:-update $(date +%H:%M:%S)}"
  git -C "$clone" push -q origin HEAD:main
  git -C "$clone" log --oneline -1
}

up() {
  [[ -f .env ]] && . ./.env
  HUB_USER=${HUB_USER:-ardendiago}
  [[ -d $WORK/repo.git ]] || push "first commit"

  # a short-lived login for Jenkins with access to the app only
  mkdir -p "$WORK/kube"
  kubectl apply -f q2a/rbac.yaml >/dev/null
  local ca token
  ca=$(kubectl config view --raw --minify --flatten -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')
  token=$(kubectl -n ete create token jenkins --duration=24h)
  cat >"$WORK/kube/config" <<KUBE
apiVersion: v1
kind: Config
clusters: [{name: m, cluster: {server: "https://minikube:8443", certificate-authority-data: $ca}}]
users: [{name: j, user: {token: $token}}]
contexts: [{name: m, context: {cluster: m, user: j}}]
current-context: m
KUBE
  chmod 644 "$WORK/kube/config"

  docker start ete-registry >/dev/null 2>&1 ||
    docker run -d --name ete-registry -p 127.0.0.1:5001:5000 registry:2 >/dev/null

  local repo=localhost:5001/catsvsdogs
  [[ -z ${DOCKERHUB_TOKEN:-} ]] || repo=$HUB_USER/catsvsdogs

  docker build -q -t ete-jenkins q2a >/dev/null
  docker rm -f ete-jenkins >/dev/null 2>&1 || true
  # The Docker socket gives Jenkins full control of this machine's Docker: local lab use only.
  docker run -d --name ete-jenkins --network minikube -p 127.0.0.1:8081:8080 \
    --group-add "$(stat -c %g /var/run/docker.sock 2>/dev/null || echo 0)" \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -v ete-jenkins-home:/var/jenkins_home \
    -v "$WORK/repo.git:/repo.git:ro" \
    -v "$WORK/kube:/kube:ro" \
    -e KUBECONFIG=/kube/config \
    -e GIT_URL="${GIT_URL:-file:///repo.git}" \
    -e JENKINSFILE="${JENKINSFILE:-q2a/Jenkinsfile}" \
    -e IMAGE_REPO="$repo" -e DOCKERHUB_USER="$HUB_USER" -e DOCKERHUB_TOKEN="${DOCKERHUB_TOKEN:-}" \
    -e JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Dhudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT=true" \
    ete-jenkins >/dev/null
  echo "Jenkins: http://localhost:8081/job/catsvsdogs/  (admin / ${JENKINS_ADMIN_PASSWORD:-admin})"
}

case ${1:-} in
  up) up ;;
  push) push "${2:-}" ;;
  down) docker stop ete-jenkins ete-registry ;;
  *) echo "Usage: $0 up|push|down" >&2; exit 1 ;;
esac
