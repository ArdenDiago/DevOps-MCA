#!/usr/bin/env bash
# Replay the lab tasks and save the text outputs. Run after ./lab.sh start (about 7 minutes).
set -uo pipefail
cd "$(dirname "$0")" || exit
[[ -f .env ]] || { echo "Run ./lab.sh start first." >&2; exit 1; }
. ./.env
mkdir -p outputs
[[ -f .lab-ip ]] || { echo "Run ./lab.sh start first." >&2; exit 1; }
IP=$(<.lab-ip)
APP=http://$IP:30523
PROM=http://$IP:30590

# Copy the prompt of the user's own terminal (bash or zsh), without colour codes.
# ponytail: reads PS1 only; prompts drawn by hooks (starship, powerlevel10k) may differ.
terminal_prompt() {
  local raw esc=$'\033' bel=$'\007' # literal bytes: macOS sed has no \x escapes
  case ${SHELL##*/} in
    zsh) raw=$(zsh -ic 'print -rn -- $'"'"'\036'"'"'; print -Pn -- "$PS1"' </dev/null 2>/dev/null) ;;
    *) raw=$(bash -ic 'printf "\036%s" "${PS1@P}"' </dev/null 2>/dev/null) ;;
  esac
  [[ $raw == *$'\036'* ]] || return 0
  printf '%s' "${raw##*$'\036'}" |
    sed -E "s/$esc\\][^$bel]*$bel//g; s/$esc\\[[0-9;?]*[A-Za-z]//g" | tr -d '\001\002\r'
}
PROMPT=$(terminal_prompt)
[[ -n $PROMPT ]] || PROMPT="[${USER:-$(id -un)}@${HOSTNAME%%.*} ${PWD##*/}]\$ "
run() { echo "${PROMPT% } $*"; "$@" 2>&1; echo; }
pause() { sleep "$1"; }
mine() { sed "s|ardendiago/|$HUB_USER/|g" "$1"; }
firing() { grep -q "\"alertname\":\"$1\"[^}]*}[^}]*}[^}]*\"state\":\"firing\"" <<<"$(curl -s "$PROM/api/v1/alerts")"; }
wait_alert() {
  for _ in $(seq 40); do firing "$1" && { echo "FIRING: $1"; return; }; pause 6; done
  echo "TIMEOUT: $1 did not fire"; FAILED=1
}
notifications() { kubectl -n monitoring logs deploy/ops-webhook --since=10m | grep "NOTIFY.*$1"; }
FAILED=0

q1a() {
  echo "Reset: 2 replicas on v1"; mine q1a/deployment.yaml | run kubectl apply -f -
  run kubectl -n ete rollout status deploy/catsvsdogs --timeout=180s
  run kubectl -n ete get deployments
  run kubectl -n ete get pods
  run kubectl -n ete get svc
  run curl -s "$APP/api/info"
  run kubectl -n ete scale deploy/catsvsdogs --replicas=4
  run kubectl -n ete rollout status deploy/catsvsdogs --timeout=180s
  run kubectl -n ete get pods
  run kubectl -n ete set image deploy/catsvsdogs "app=$HUB_USER/catsvsdogs:v2"
  run kubectl -n ete rollout status deploy/catsvsdogs --timeout=180s
  run kubectl -n ete rollout history deploy/catsvsdogs
  pause 35 # let old Pods finish terminating
  run kubectl -n ete get deployments -o wide
  run kubectl -n ete get pods
  run curl -s "$APP/api/info"
}

q1b() {
  kubectl -n ete delete job catsvsdogs-seed cleanup-manual --ignore-not-found >/dev/null
  run kubectl apply -f q1b/job.yaml -f q1b/cronjob.yaml
  run kubectl -n ete wait --for=condition=complete job/catsvsdogs-seed --timeout=150s
  run kubectl -n ete logs job/catsvsdogs-seed
  run kubectl -n ete create job cleanup-manual --from=cronjob/catsvsdogs-cleanup
  run kubectl -n ete wait --for=condition=complete job/cleanup-manual --timeout=150s
  run kubectl -n ete logs job/cleanup-manual
  run kubectl -n ete get jobs
  run kubectl -n ete get cronjobs
  run kubectl -n ete get configmap,secret
  run kubectl -n ete describe secret catsvsdogs-db
  run helm upgrade cvd q1b/chart -n ete-helm --set "image.repository=$HUB_USER/catsvsdogs" \
    --set image.tag=v2 --set "config.title=Cats vs Dogs - $(date +%H:%M)" --wait --timeout 3m
  run helm list -n ete-helm
  run helm history cvd -n ete-helm
  run kubectl -n ete-helm get pods
  run kubectl -n ete-helm exec deploy/cvd -- printenv TITLE
}

outage() {
  date
  run kubectl -n ete scale deploy/catsvsdogs --replicas=0
  wait_alert CatsVsDogsDown; date
  pause 15
  run kubectl -n ete scale deploy/catsvsdogs --replicas=4
  run kubectl -n ete rollout status deploy/catsvsdogs --timeout=180s
  pause 75 # wait for the RESOLVED notification
  notifications CatsVsDogsDown
}

cpu() {
  date
  for _ in $(seq 30); do
    for _ in $(seq 12); do curl -s -m 20 "$APP/api/burn?seconds=10" >/dev/null & done
    pause 8
    firing CatsVsDogsHighCPU && break
  done
  wait_alert CatsVsDogsHighCPU; date
  pause 20
  notifications HighCPU
  wait
}

q3() {
  run curl -s -X POST -d "text=Persisted by MongoDB" http://localhost:3000/
  run docker compose -f q3/docker-compose.yml down
  run docker compose -f q3/docker-compose.yml up -d --no-build --wait
  run docker compose -f q3/docker-compose.yml ps
  run curl -s http://localhost:3000/
  run docker network ls --filter name=notes
  run docker volume ls --filter name=mongo-data
}
q4() {
  kubectl -n ete delete job collect-manual-1 collect-manual-2 collect-manual-3 backup-manual --ignore-not-found >/dev/null
  for n in 1 2 3; do
    for o in cats cats dogs; do curl -s "$APP/api/vote?option=$o" >/dev/null; done
    run kubectl -n ete create job "collect-manual-$n" --from=cronjob/catsvsdogs-collect
    run kubectl -n ete wait --for=condition=complete "job/collect-manual-$n" --timeout=150s
  done
  run kubectl -n ete create job backup-manual --from=cronjob/catsvsdogs-backup
  run kubectl -n ete wait --for=condition=complete job/backup-manual --timeout=150s
  run kubectl -n ete logs job/backup-manual
  run kubectl -n ete get cronjobs
  run kubectl -n ete get pvc
  run kubectl -n central get deploy,pods,pvc
  run curl -s "$APP/api/history"
}

export HUB_USER

# save <function> <file> : print and store. PIPESTATUS keeps a failed wait visible.
save() {
  echo "== $2"
  { "$1"; ((FAILED == 0)); } | tee "outputs/$2" || STATUS=1
}
STATUS=0
save q1a q1a.txt
save q1b q1b.txt
save outage q2b-alerts.txt
save cpu q2b-cpu-alert.txt
save q3 q3-compose.txt
save q4 q4.txt
./lab.sh urls
((STATUS == 0)) && echo "Done. See outputs/" || { echo "Finished with a missed alert. Check outputs/" >&2; exit 1; }
