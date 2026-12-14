#!/usr/bin/env bash
# Start or stop the whole lab.
#   ./lab.sh start   get the 2 images (pull, else build), deploy everything
#   ./lab.sh stop    stop all containers (data is kept)
#   ./lab.sh outputs replay the tasks and save the text outputs
# Skip the questions with: HUB_USER=name PUSH=n ./lab.sh start
set -euo pipefail
cd "$(dirname "$0")"

case $(uname -s) in
  Linux | Darwin) ;; # Darwin is macOS. WSL reports Linux.
  *) echo "On Windows, run this inside WSL (type: wsl), not PowerShell, CMD or Git Bash." >&2; exit 1 ;;
esac

# Mac and Windows cannot reach the minikube address, so forward the ports to localhost.
# Each loop reconnects when its Pod is replaced.
forward() { # namespace service local-port service-port
  (
    trap '' HUP
    trap 'kill "$p" 2>/dev/null; exit 0' TERM
    while :; do
      kubectl -n "$1" port-forward "svc/$2" "$3:$4" &
      p=$!
      wait "$p"
      sleep 1
    done
  ) >/dev/null 2>&1 </dev/null &
  echo $! >>.forward.pids
}

stop_forwards() {
  [[ -f .forward.pids ]] || return 0
  local pid
  while read -r pid; do
    # skip a number that now belongs to another program
    [[ $(ps -p "$pid" -o command= 2>/dev/null) == *lab.sh* ]] && kill "$pid"
  done <.forward.pids
  rm -f .forward.pids
}

connect() {
  stop_forwards
  local ip
  ip=$(minikube ip 2>/dev/null)
  if [[ -n ${FORWARD:-} ]] || ! curl -fs -m 5 -o /dev/null "http://$ip:30523/healthz"; then
    ip=127.0.0.1
    forward ete catsvsdogs 30523 80
    forward monitoring prometheus 30590 9090
    forward monitoring alertmanager 30593 9093
    forward monitoring grafana 30530 3000
  fi
  echo "$ip" >.lab-ip
}

need() { for c in "$@"; do command -v "$c" >/dev/null || { echo "Please install $c first." >&2; exit 1; }; done; }

hub_user() {
  [[ -n ${HUB_USER:-} ]] || { [[ -f .env ]] && . ./.env; } || true
  [[ -n ${HUB_USER:-} ]] || read -rp "Your Docker Hub username: " HUB_USER
  [[ $HUB_USER =~ ^[a-z0-9]{4,30}$ ]] || { echo "Invalid Docker Hub username: '$HUB_USER'" >&2; exit 1; }
  echo "HUB_USER=$HUB_USER" > .env
  export HUB_USER
}

# image <name:tag> [build args...] <folder> : use the Docker Hub copy only if it was
# built from the same source files; otherwise build it.
image() {
  local ref=$HUB_USER/$1 dir src
  shift
  dir=${*: -1}
  src=$(find "$dir" -type f ! -path '*/node_modules/*' ! -path '*/__pycache__/*' | LC_ALL=C sort |
    while read -r f; do cat "$f"; done | cksum | tr -d ' ')
  if docker pull -q "$ref" >/dev/null 2>&1 &&
    [[ $(docker image inspect -f '{{index .Config.Labels "src"}}' "$ref") == "$src" ]]; then
    echo "Pulled $ref"
  else
    echo "No up-to-date $ref on Docker Hub. Building it."
    docker build -q -t "$ref" --label "src=$src" "$@" >/dev/null
    BUILT+=("$ref")
  fi
}

# Manifests name my images; point them at this user's repository.
mine() { sed "s|ardendiago/|$HUB_USER/|g; s|catsvsdogs:v1|catsvsdogs:v2|" "$1"; }

# Where to open each site.
urls() {
  [[ -f .lab-ip ]] || { echo "Run ./lab.sh start first." >&2; exit 1; }
  local ip; ip=$(<.lab-ip)
  cat <<URLS

Cats vs Dogs  http://$ip:30523
Analysis      http://$ip:30523/analytics
Prometheus    http://$ip:30590
Alertmanager  http://$ip:30593
Grafana       http://$ip:30530/d/catsvsdogs
Notes app     http://localhost:3000
URLS
}

start() {
  need docker minikube kubectl helm curl
  docker info >/dev/null 2>&1 || { echo "Docker is not running. Start Docker (Docker Desktop on Mac and Windows, with WSL integration on), then retry." >&2; exit 1; }
  hub_user
  BUILT=()
  image catsvsdogs:v1 --build-arg APP_VERSION=1.0.0 app
  image catsvsdogs:v2 --build-arg APP_VERSION=2.0.0 app
  image ete-notes:1.0.0 q3

  if ((${#BUILT[@]})); then
    [[ -n ${PUSH:-} ]] || read -rp "Push the built images to Docker Hub? [y/N] " PUSH
    if [[ $PUSH == [yY]* ]]; then
      docker login -u "$HUB_USER"
      for ref in "${BUILT[@]}"; do docker push "$ref"; done
    fi
  fi

  minikube start
  # `minikube image load` can silently keep an old image that is in use, so load it directly.
  for tag in v1 v2; do
    docker save "$HUB_USER/catsvsdogs:$tag" | (eval "$(minikube docker-env --shell bash)" && docker load -q)
  done

  # Q1
  kubectl apply -f q1a/namespace.yaml
  kubectl apply -f q1b/configmap.yaml -f q1b/secret.yaml -f q1b/redis.yaml
  mine q1a/deployment.yaml | kubectl apply -f -
  kubectl apply -f q1a/service.yaml
  # restart so Pods pick up a rebuilt image or changed settings
  kubectl -n ete rollout restart deploy/catsvsdogs
  kubectl -n ete rollout status deploy/catsvsdogs --timeout=300s
  kubectl apply -f q1b/job.yaml -f q1b/cronjob.yaml
  # Q4: central history store, collector and backup
  kubectl apply -f q4/central.yaml
  kubectl -n central rollout status deploy/redis --timeout=300s
  for f in q4/*-cronjob.yaml; do mine "$f" | kubectl apply -f -; done
  helm upgrade --install cvd q1b/chart -n ete-helm --create-namespace \
    --set image.repository="$HUB_USER/catsvsdogs" --set image.tag=v2

  # Q2b
  ./q2b/apply.sh

  # Q3
  docker compose -f q3/docker-compose.yml up -d --no-build --wait

  for d in prometheus alertmanager ops-webhook grafana; do
    kubectl -n monitoring rollout status "deploy/$d" --timeout=300s
  done
  connect
  urls
}

stop() {
  need docker minikube
  [[ -f .env ]] && . ./.env
  stop_forwards
  rm -f .lab-ip
  docker stop ete-jenkins ete-registry >/dev/null 2>&1 || true
  HUB_USER=${HUB_USER:-ardendiago} docker compose -f q3/docker-compose.yml stop
  minikube stop
}

case ${1:-} in
  start) start ;;
  stop) stop ;;
  urls) urls ;;
  outputs) exec ./outputs.sh ;;
  jenkins) exec q2a/jenkins.sh up ;;
  *) echo "Usage: $0 start|stop|outputs|urls|jenkins" >&2; exit 1 ;;
esac
