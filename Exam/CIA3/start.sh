#!/usr/bin/env bash
# CIA3 - Kubernetes practical.
# Usage: ./start.sh [up [1-10] | verify | break | fix | down]
set -euo pipefail
cd "$(dirname "$0")"

# ---------- 10 ready-made public images ----------
# title | image | container port | extra ConfigMap entries (;-separated) | secret keys
APPS=(
  "Hello Kubernetes (Node.js)|paulbouwer/hello-kubernetes:1.10.1|8080|MESSAGE=CIA3 Kubernetes Practical - served from a ConfigMap|DB_USER DB_PASSWORD API_KEY"
  "Nginx web server|nginx:1.27-alpine|80||DB_USER DB_PASSWORD API_KEY"
  "Apache httpd web server|httpd:2.4-alpine|80||DB_USER DB_PASSWORD API_KEY"
  "Podinfo (Go microservice UI)|ghcr.io/stefanprodan/podinfo:6.7.1|9898|PODINFO_UI_MESSAGE=CIA3 Kubernetes Practical;PODINFO_UI_COLOR=#34577c|DB_USER DB_PASSWORD API_KEY"
  "Grafana dashboards|grafana/grafana:11.3.0|3000|GF_USERS_DEFAULT_THEME=light;GF_ANALYTICS_REPORTING_ENABLED=false|GF_SECURITY_ADMIN_USER GF_SECURITY_ADMIN_PASSWORD"
  "Vaultwarden password manager|vaultwarden/server:1.32.7|80|SIGNUPS_ALLOWED=false;WEB_VAULT_ENABLED=true|ADMIN_TOKEN"
  "Adminer DB admin UI (PHP)|adminer:4.8.1|8080|ADMINER_DESIGN=pepa-linha|DB_USER DB_PASSWORD API_KEY"
  "VS Code in browser (code-server)|codercom/code-server:4.96.4|8080||PASSWORD"
  "Node-RED flow editor|nodered/node-red:4.0|1880|TZ=Asia/Kolkata|DB_USER DB_PASSWORD API_KEY"
  "HTTP echo server (Node.js)|mendhak/http-https-echo:35|8080|HTTP_PORT=8080|DB_USER DB_PASSWORD API_KEY"
)

# Show a one-line description, then the exact command, then run it.
run() {
  printf '\n\033[1;33m>> %s\033[0m\n\n\n\033[1;32m%s\033[0m\n' "$1" "$2"
  eval "$2"
}

[[ -f .env ]] && { set -a; source .env; set +a; }

ensure_cluster() {
  if ! kubectl cluster-info >/dev/null 2>&1; then
    run "No cluster reachable - start a local Kubernetes cluster with minikube" \
        "minikube start --driver=docker"
  fi
  run "Show the cluster nodes" "kubectl get nodes -o wide"
}

choose_app() {
  local choice="${1:-${APP_CHOICE:-}}" i
  if [[ -z "$choice" ]]; then
    echo; echo "Choose the application to deploy:"
    for i in "${!APPS[@]}"; do
      IFS='|' read -r t img _ <<<"${APPS[$i]}"
      printf '  %2d) %-34s %s\n' $((i+1)) "$t" "$img"
    done
    read -rp "Enter 1-${#APPS[@]}: " choice
  fi
  [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#APPS[@]} )) \
    || { echo "Invalid choice: $choice"; exit 1; }
  IFS='|' read -r APP_TITLE APP_IMAGE APP_PORT APP_CONFIG APP_SECRETS <<<"${APPS[$((choice-1))]}"
  APP_KEY="app$choice"
  echo; echo "Selected: $APP_TITLE  ($APP_IMAGE, port $APP_PORT)"
}

collect_secrets() {
  # Write secrets to a temp env-file (mode 600) so values never appear on screen.
  echo; echo "Secrets for this app: $APP_SECRETS"
  ( umask 077; : > .secret.env )
  local k v
  for k in $APP_SECRETS; do
    v="${!k:-}"
    if [[ -n "$v" ]]; then
      echo "  $k: taken from .env"
    else
      read -rsp "  Enter $k: " v; echo
      [[ -n "$v" ]] || { echo "$k cannot be empty"; exit 1; }
    fi
    printf '%s=%s\n' "$k" "$v" >> .secret.env
  done
}

update_files() {
  { echo "APP_TITLE=$APP_TITLE"; echo "APP_ENV=production"; echo "LOG_LEVEL=info"
    [[ -n "$APP_CONFIG" ]] && tr ';' '\n' <<<"$APP_CONFIG"; } > .config.env

  run "Task 1: Put the chosen image, port and name into the Deployment manifest" \
      "sed -i -e 's|^\(\s*image: \).*|\1$APP_IMAGE|' -e 's|containerPort: [0-9]*|containerPort: $APP_PORT|' -e 's|app.kubernetes.io/name: [a-z0-9]*|app.kubernetes.io/name: $APP_KEY|g' -e 's|^# App: .*|# App: $APP_TITLE|' k8s/03-deployment.yaml"
  run "Task 1: Check the updated lines" \
      "grep -nE '# App:|image:|containerPort:' k8s/03-deployment.yaml"

  run "Task 7: Create the broken Deployment (non-existent image tag + wrong ConfigMap name)" \
      "sed -e 's|^\(\s*image: .*\):.*|\1:9.9.9-doesnotexist|' -e 's|name: webapp-config }|name: webapp-configuration }|' k8s/03-deployment.yaml > troubleshoot/broken-deployment.yaml"
}

up() {
  choose_app "${1:-}"
  collect_secrets
  update_files
  ensure_cluster

  run "Create the namespace cia3" \
      "kubectl apply -f k8s/00-namespace.yaml"

  run "Task 3: Generate the ConfigMap manifest from app settings" \
      "kubectl create configmap webapp-config -n cia3 --from-env-file=.config.env --dry-run=client -o yaml > k8s/01-configmap.yaml"
  run "Task 3: Create the ConfigMap" \
      "kubectl apply -f k8s/01-configmap.yaml"

  run "Task 4: Generate the Secret manifest from the entered secrets (values hidden)" \
      "kubectl create secret generic webapp-secret -n cia3 --from-env-file=.secret.env --dry-run=client -o yaml > k8s/02-secret.yaml"
  rm -f .secret.env
  run "Task 4: Create the Secret" \
      "kubectl apply -f k8s/02-secret.yaml"

  run "Task 1: Create the Deployment ($APP_IMAGE, 2 replicas)" \
      "kubectl apply -f k8s/03-deployment.yaml"
  run "Task 1: Wait until all pods are running" \
      "kubectl -n cia3 rollout status deployment/webapp --timeout=300s"

  run "Task 2: Expose the app with a NodePort Service (port 30080)" \
      "kubectl apply -f k8s/04-service.yaml"

  run "Task 5: Remove any earlier run of the Job" \
      "kubectl -n cia3 delete job db-migration-job --ignore-not-found"
  run "Task 5: Create the one-time Job" \
      "kubectl apply -f k8s/05-job.yaml"
  run "Task 5: Wait for the Job to complete" \
      "kubectl -n cia3 wait --for=condition=complete job/db-migration-job --timeout=120s"

  run "Task 6: Create the CronJob (runs every minute)" \
      "kubectl apply -f k8s/06-cronjob.yaml"

  verify
}

verify() {
  mkdir -p outputs
  {
    set +e   # keep collecting evidence even if one check fails
    run "Task 8: List every resource in the namespace" \
        "kubectl -n cia3 get all,configmap,secret,cronjob -o wide"
    run "Task 1: Pods are Running and Ready" \
        "kubectl -n cia3 get pods -o wide --show-labels"
    run "Task 2: Service and its pod endpoints" \
        "kubectl -n cia3 get svc,endpoints webapp-svc"
    run "Task 2: Call the app through the Service from inside the cluster" \
        "kubectl -n cia3 run curl-test --rm -i --restart=Never --image=busybox:1.36 -- wget -qO- -T 5 http://webapp-svc 2>&1 | head -c 800; echo"
    run "Task 2: Call the app through the NodePort from this machine" \
        "curl -s -o /dev/null -w 'HTTP %{http_code}\\n' http://\$(minikube ip 2>/dev/null):30080"
    run "Task 3: ConfigMap contents" \
        "kubectl -n cia3 describe configmap webapp-config"
    run "Task 3: ConfigMap values inside the running pod" \
        "kubectl -n cia3 exec deploy/webapp -- printenv APP_TITLE APP_ENV LOG_LEVEL"
    run "Task 4: Secret object (values are not shown)" \
        "kubectl -n cia3 describe secret webapp-secret"
    run "Task 4: Secret files inside the running pod (values masked)" \
        "kubectl -n cia3 exec deploy/webapp -- sh -c 'for f in /etc/app-secret/*; do echo \"\$(basename \$f)=\$(head -c2 \$f)****\"; done'"
    run "Task 5: Job status" \
        "kubectl -n cia3 get job db-migration-job"
    run "Task 5: Job output" \
        "kubectl -n cia3 logs job/db-migration-job"
    run "Task 6: CronJob and the Jobs it created" \
        "kubectl -n cia3 get cronjob webapp-healthcheck; kubectl -n cia3 get jobs"
    run "Task 6: Output of the latest CronJob run" \
        "kubectl -n cia3 logs \$(kubectl -n cia3 get jobs -o name | grep healthcheck | tail -1) 2>/dev/null || echo 'CronJob has not run yet - wait 1 minute and run ./start.sh verify again'"
    run "Task 8: Open the app in the browser at this URL" \
        "echo http://\$(minikube ip 2>/dev/null):30080"
  } 2>&1 | tee "outputs/verify-$(date +%H%M%S).txt"
}

break_app() {
  [[ -f troubleshoot/broken-deployment.yaml ]] || { echo "Run ./start.sh up first"; exit 1; }
  {
    run "Task 7: Replace the Deployment with a broken one (bad image tag + wrong ConfigMap name)" \
        "kubectl replace --force -f troubleshoot/broken-deployment.yaml"
    sleep 20
    run "Task 7: Pods are failing" \
        "kubectl -n cia3 get pods"
    run "Task 7: Find the cause in the pod events" \
        "kubectl -n cia3 describe pods -l app=webapp | grep -A10 '^Events:' | head -24"
    run "Task 7: Compare the broken image with the correct one" \
        "kubectl -n cia3 get deploy webapp -o jsonpath='{.spec.template.spec.containers[0].image}{\"\\n\"}'; grep 'image:' k8s/03-deployment.yaml"
  } 2>&1 | tee outputs/broken.txt
}

fix_app() {
  {
    run "Task 7: Restore the correct Deployment manifest" \
        "kubectl apply -f k8s/03-deployment.yaml"
    run "Task 7: Wait until the app is healthy again" \
        "kubectl -n cia3 rollout status deployment/webapp --timeout=300s"
    run "Task 7: Pods are Running again" \
        "kubectl -n cia3 get pods -o wide"
  } 2>&1 | tee outputs/fixed.txt
}

down() {
  run "Delete everything created for CIA3" "kubectl delete namespace cia3 --ignore-not-found"
  rm -f k8s/02-secret.yaml
}

mkdir -p outputs
case "${1:-up}" in
  up)     up "${2:-}" ;;
  verify) verify ;;
  break)  break_app ;;
  fix)    fix_app ;;
  down)   down ;;
  *) echo "Usage: $0 [up [1-10] | verify | break | fix | down]"; exit 1 ;;
esac
