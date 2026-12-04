# CIA 3 – Deploy and Manage a Web Application Using Kubernetes

You pick one of 10 public images when you run the script. Nothing is built. Secrets come from `.env`. Any secret missing from `.env` is asked for (input hidden).

| # | App | Image | Port | Secrets |
|---|---|---|---|---|
| 1 | Hello Kubernetes | paulbouwer/hello-kubernetes:1.10.1 | 8080 | DB_USER DB_PASSWORD API_KEY |
| 2 | Nginx | nginx:1.27-alpine | 80 | DB_USER DB_PASSWORD API_KEY |
| 3 | Apache httpd | httpd:2.4-alpine | 80 | DB_USER DB_PASSWORD API_KEY |
| 4 | Podinfo | ghcr.io/stefanprodan/podinfo:6.7.1 | 9898 | DB_USER DB_PASSWORD API_KEY |
| 5 | Grafana | grafana/grafana:11.3.0 | 3000 | GF_SECURITY_ADMIN_USER GF_SECURITY_ADMIN_PASSWORD |
| 6 | Vaultwarden | vaultwarden/server:1.32.7 | 80 | ADMIN_TOKEN |
| 7 | Adminer | adminer:4.8.1 | 8080 | DB_USER DB_PASSWORD API_KEY |
| 8 | code-server | codercom/code-server:4.96.4 | 8080 | PASSWORD |
| 9 | Node-RED | nodered/node-red:4.0 | 1880 | DB_USER DB_PASSWORD API_KEY |
| 10 | HTTP echo | mendhak/http-https-echo:35 | 8080 | DB_USER DB_PASSWORD API_KEY |

Before it runs each command, the script prints `>> what it does`, then the exact command. Take your screenshots from that output. `verify`, `break` and `fix` also save their output in `outputs/`.

## Run
```bash
cp .env.example .env      # fill in secrets (or leave empty to be prompted)
./start.sh up             # menu -> pick app -> secrets -> tasks 1-6 -> verify
./start.sh up 5           # same, skip menu (Grafana)
./start.sh verify         # task 8 evidence again
./start.sh break          # task 7: introduce fault
./start.sh fix            # task 7: restore
./start.sh down           # delete namespace cia3
```
Open the app at `http://$(minikube ip):30080`.

## Files
| Task | File | Resource |
|---|---|---|
| 1 | `k8s/03-deployment.yaml` | Deployment, 2 replicas, TCP readiness/liveness probes. `start.sh` updates image/port/label with `sed`. |
| 2 | `k8s/04-service.yaml` | Service type NodePort 30080 -> named container port `http` |
| 3 | `k8s/01-configmap.yaml` (generated) | ConfigMap `webapp-config` -> env vars via `envFrom` |
| 4 | `k8s/02-secret.yaml` (generated, git-ignored) | Secret `webapp-secret` -> env vars + files in `/etc/app-secret` |
| 5 | `k8s/05-job.yaml` | Job `db-migration-job`, one-time simulated migration |
| 6 | `k8s/06-cronjob.yaml` | CronJob `webapp-healthcheck`, every minute calls the Service |
| 7 | `troubleshoot/broken-deployment.yaml` (made with `sed`) | Broken Deployment: bad image tag + wrong ConfigMap name |

## Task 7 – Troubleshooting
1. `./start.sh break` replaces the Deployment with the broken one. Pods show `ErrImagePull` / `ImagePullBackOff`, and the app is down.
2. Diagnose: `kubectl -n cia3 get pods`, `kubectl -n cia3 describe pod <pod>` (Events: image tag `9.9.9-doesnotexist` not found. After that is fixed: ConfigMap `webapp-configuration` not found).
3. Fix: `./start.sh fix` (applies the correct manifest), then `kubectl -n cia3 rollout status deployment/webapp`.

## Useful kubectl commands for screenshots
```bash
kubectl get all,cm,secret,cronjob -n cia3
kubectl -n cia3 describe deploy webapp
kubectl -n cia3 exec deploy/webapp -- printenv APP_TITLE APP_ENV
kubectl -n cia3 logs job/db-migration-job
kubectl -n cia3 get jobs --watch
```
