# ETE MCA523-5 DevOps

| Question | Files | Evidence in `outputs/` |
|---|---|---|
| 1a | `q1a/` | `q1a.txt`, `q1a-app-v2.png` |
| 1b | `q1b/` (includes Helm chart `q1b/chart/`) | `q1b.txt` |
| 2a | `app/`, `q2a/` (Jenkins) | `q2a-*` |
| 2b | `q2b/` | `q2b-alerts.txt`, `q2b-cpu-alert.txt`, `q2b-*.png` |
| Extension | `q4/` (history, backup, `/analytics`) | `q4.txt`, `q4-analytics.png` |
| 3 | `q3/`, `.github/workflows/ete-q3-node.yaml` | `q3-compose.txt`, `q3-app.png` |

## Run

```bash
./lab.sh start   # asks for your Docker Hub username, then pulls or builds the images
./lab.sh stop    # stops all containers, keeps data
./lab.sh jenkins # Q2a: Jenkins at http://localhost:8081, then q2a/jenkins.sh push
./lab.sh outputs # replays the tasks and rewrites the .txt files in outputs/
```

Works on Linux, macOS and Windows (inside WSL, not PowerShell). Install Docker, minikube, kubectl, Helm and curl first. On Mac and WSL, `lab.sh` forwards the sites to `127.0.0.1`; use `./lab.sh urls` for the addresses. Tested on Linux only.

Manual steps:

```bash
minikube start
docker build -t ardendiago/catsvsdogs:v1 --build-arg APP_VERSION=1.0.0 app
docker build -t ardendiago/catsvsdogs:v2 --build-arg APP_VERSION=2.0.0 app
minikube image load ardendiago/catsvsdogs:v1
minikube image load ardendiago/catsvsdogs:v2

kubectl apply -f q1a/namespace.yaml
kubectl apply -f q1b/configmap.yaml -f q1b/secret.yaml -f q1b/redis.yaml
kubectl apply -f q1a/deployment.yaml -f q1a/service.yaml
kubectl apply -f q1b/job.yaml -f q1b/cronjob.yaml
helm install cvd q1b/chart -n ete-helm --create-namespace
./q2b/apply.sh
(cd q3 && docker compose up -d --build)
```

| Service | URL |
|---|---|
| Cats vs Dogs | `http://$(minikube ip):30523` |
| Prometheus | `http://$(minikube ip):30590` |
| Alertmanager | `http://$(minikube ip):30593` |
| Grafana | `http://$(minikube ip):30530/d/catsvsdogs` |
| Q3 notes app | `http://localhost:3000` |

## 2b: observed behaviour

- **CPU load:** `/api/burn` drove each Pod to its 0.2 core limit, where Kubernetes throttles it. A burst of about one minute did not fire `CatsVsDogsHighCPU`, because the rule needs the one-minute average to stay above 0.16 cores for 30 seconds. Sustained load fired it after about 90 seconds. Memory stayed near 12 to 15 MiB, well under the 128 MiB limit.
- **Outage:** after scaling to 0, available Pods dropped to 0 and `CatsVsDogsDown` fired in under a minute. The webhook received the FIRING notification.
- **Recovery:** after scaling back to 4, all Pods returned and the webhook received RESOLVED.
