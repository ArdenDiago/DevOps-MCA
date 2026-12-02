#!/usr/bin/env bash
set -euo pipefail

CONTAINER_NAME="z2h-control-plane"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "${1:-}" in
  start)
    echo "Starting Kubernetes cluster ($CONTAINER_NAME)..."
    docker start "$CONTAINER_NAME" >/dev/null
    kubectl config use-context kind-z2h >/dev/null
    echo "Waiting for node to be Ready..."
    kubectl wait --for=condition=Ready node --all --timeout=90s
    echo "Applying CIA 3 manifests..."
    kubectl apply -f "$SCRIPT_DIR/01-configmap.yaml" \
                  -f "$SCRIPT_DIR/02-secret.yaml" \
                  -f "$SCRIPT_DIR/03-deployment.yaml" \
                  -f "$SCRIPT_DIR/04-service.yaml" \
                  -f "$SCRIPT_DIR/05-job.yaml" \
                  -f "$SCRIPT_DIR/06-cronjob.yaml" \
                  -f "$SCRIPT_DIR/07-game-configmap.yaml"
    pkill -f "kubectl port-forward svc/webapp-service 8080:80" 2>/dev/null || true
    nohup kubectl port-forward svc/webapp-service 8080:80 >/tmp/cia3-portforward.log 2>&1 &
    echo "Cluster and CIA 3 resources are up. App available at http://localhost:8080"
    ;;
  stop)
    echo "Stopping port-forward and Kubernetes cluster ($CONTAINER_NAME)..."
    pkill -f "kubectl port-forward svc/webapp-service 8080:80" 2>/dev/null || true
    docker stop "$CONTAINER_NAME" >/dev/null
    echo "Cluster stopped. No Docker containers are running."
    ;;
  status)
    docker ps --filter "name=$CONTAINER_NAME" --format "table {{.Names}}\t{{.Status}}"
    if docker ps --filter "name=$CONTAINER_NAME" --filter "status=running" -q | grep -q .; then
      kubectl get nodes,pods,svc,jobs,cronjobs
    fi
    ;;
  *)
    echo "Usage: $0 {start|stop|status}"
    exit 1
    ;;
esac
