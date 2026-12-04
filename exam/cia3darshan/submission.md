# CIA 3 – Kubernetes Practical Assessment (CO3)

## Cluster Control Script
Use `cia3-cluster.sh` to start or stop the local `kind` Kubernetes cluster (`z2h-control-plane`) on demand so Docker containers do not stay running in the background:

```bash
./cia3-cluster.sh start   # Starts z2h-control-plane, waits for Ready, applies all manifests
./cia3-cluster.sh status  # Shows container and Kubernetes resource status
./cia3-cluster.sh stop    # Stops z2h-control-plane
```

---

## Implementation Summary (Tasks 1–8)

| Task | Resource | Manifest | Purpose |
| :--- | :--- | :--- | :--- |
| 1 | `Deployment` | `03-deployment.yaml` | Runs 2 replicas of `nginx:alpine` with readiness/liveness probes and resource limits. |
| 2 | `Service` | `04-service.yaml` | Exposes `webapp-deployment` via `NodePort` (`80:30080`). |
| 3 | `ConfigMap` | `01-configmap.yaml` | Stores `APP_ENV`, `APP_TITLE`, and `LOG_LEVEL`, injected via `envFrom`. |
| 4 | `Secret` | `02-secret.yaml` | Stores `API_KEY` and `DB_PASSWORD`, injected via `envFrom`. |
| 5 | `Job` | `05-job.yaml` | Runs a one-time `busybox:1.36` migration task to completion (`1/1`). |
| 6 | `CronJob` | `06-cronjob.yaml` | Runs a scheduled health check every minute (`*/1 * * * *`). |
| 7 | Troubleshooting | — | Simulated `ErrImagePull` / `ImagePullBackOff` with `nginx:nonexistent-tag`, diagnosed via `kubectl get pods` and `kubectl get events`, and restored to `nginx:alpine`. |

---

## Verified `kubectl` Outputs

### 1. Resource Status (`kubectl get pods,svc,cm,secret,jobs,cronjobs`)
```text
NAME                                      READY   STATUS      RESTARTS   AGE
pod/db-migration-job-8q7gt                0/1     Completed   0          44s
pod/health-check-cronjob-29936426-pb52z   0/1     Completed   0          30s
pod/webapp-deployment-74b9df96fd-fnq2d    1/1     Running     0          44s
pod/webapp-deployment-74b9df96fd-m5dcg    1/1     Running     0          44s

NAME                     TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)        AGE
service/kubernetes       ClusterIP   10.96.0.1       <none>        443/TCP        2d1h
service/webapp-service   NodePort    10.96.241.155   <none>        80:30080/TCP   59s

NAME                         DATA   AGE
configmap/kube-root-ca.crt   1      2d1h
configmap/webapp-config      3      60s

NAME                   TYPE     DATA   AGE
secret/webapp-secret   Opaque   2      60s

NAME                                      STATUS     COMPLETIONS   DURATION   AGE
job.batch/db-migration-job                Complete   1/1           15s        59s
job.batch/health-check-cronjob-29936426   Complete   1/1           2s         30s

NAME                                 SCHEDULE      TIMEZONE   SUSPEND   ACTIVE   LAST SCHEDULE   AGE
cronjob.batch/health-check-cronjob   */1 * * * *   <none>     False     0        30s             59s
```

### 2. ConfigMap & Secret Injection (`kubectl exec <pod> -- env`)
```text
API_KEY=cia3-secret-api-key-2026
APP_ENV=production
APP_TITLE=DevOps CIA 3 Web Application
DB_PASSWORD=super-secure-password
LOG_LEVEL=info
```

### 3. Service HTTP Verification (`kubectl port-forward svc/webapp-service 18080:80` + `curl -sI http://localhost:18080`)
```text
HTTP/1.1 200 OK
Server: nginx/1.31.10
Content-Type: text/html
Content-Length: 896
```

### 4. Job & CronJob Logs
```text
Running one-time database migration...
Migration completed successfully.

Scheduled health check at Wed Dec  2 04:26:00 UTC 2026
```

### 5. Troubleshooting (Task 7)
- **Fault:** `kubectl set image deployment/webapp-deployment webapp=nginx:nonexistent-tag`
- **Observed:** Pod entered `ErrImagePull` / `ImagePullBackOff` in `kubectl get pods` and `kubectl get events`.
- **Fix:** `kubectl set image deployment/webapp-deployment webapp=nginx:alpine`
- **Result:** `deployment "webapp-deployment" successfully rolled out`
