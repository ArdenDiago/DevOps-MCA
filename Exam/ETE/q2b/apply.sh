#!/usr/bin/env bash
# Install Prometheus, Alertmanager and Grafana from the config files in this folder.
set -euo pipefail
cd "$(dirname "$0")"
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
cm() { local n=$1; shift; kubectl -n monitoring create configmap "$n" "$@" --dry-run=client -o yaml | kubectl apply -f -; }
cm prometheus-config --from-file=prometheus.yml --from-file=alert-rules.yml
cm alertmanager-config --from-file=alertmanager.yml
cm grafana-datasource --from-file=datasource.yml=grafana-datasource.yml
cm grafana-provider --from-file=provider.yml=grafana-provider.yml
cm grafana-dashboard --from-file=dashboard.json
sed "s|ardendiago/|${HUB_USER:-ardendiago}/|g" stack.yaml | kubectl apply -f -
