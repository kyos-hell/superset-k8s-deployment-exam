# Architecture & Components

## Vue d'ensemble de l'architecture

```
┌───────────────────────────────────────────────────────────────┐
│                      Internet / Users                          │
│                    (51.15.252.131:8088)                       │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        │ HTTP/HTTPS
                        │
        ┌───────────────▼──────────────────┐
        │     Ingress Controller (NGINX)   │
        │      (ingress-nginx / Port 80)   │
        └───────────────┬──────────────────┘
                        │
        ┌───────────────▼──────────────┐
        │   Kubernetes Service(ClusterIP)
        │        superset:8088          │
        └───────────────┬──────────────┘
                        │
        ┌───────────────▼────────────────────────────────────┐
        │          Superset Pods (replicas: 2)               │
        │─────────────────────────────────────────────────────│
        │  Pod 1: superset-xyz1        │  Pod 2: superset-xyz2│
        │  - Container: superset       │  - Container: superset
        │  - Port: 8088                │  - Port: 8088
        │  - Resources: 2CPU, 2Gi RAM  │  - Resources: 2CPU, 2Gi RAM
        └──────────────┬────────────────┬──────────────────┘
                       │                │
        ┌──────────────┴────────────────┘
        │
        │ (Reachable via service discovery)
        │
        ├─────────────────┬────────────────────────────────┐
        │                 │                                │
    ┌───▼───┐         ┌──▼──┐              ┌──────────────▼──┐
    │ Redis │         │      │      (PostgreSQL)              │
    │       │         │      │               │                │
    │:6379  │   ┌─────┤      │─────────────┬─────────────────┤
    └───┬───┘   │     │      │             │                 │
        │       │     └──────┘             │   superset_db   │
    (Cache)     │         Metadata DB      │   (Standalone)  │
                │                          │                 │
                └──────────────────────────┴─────────────────┘
                        (PostgreSQL Host)
```

## Composants

### 1. **Ingress Controller (NGINX)**
- **Namespace**: `ingress-nginx`
- **Rôle**: Router le trafic HTTP/HTTPS vers Superset
- **Port hôte**: 80, 443, 8088
- **StatelessSet Deployment**

### 2. **Apache Superset** (via Helm Chart officiel)
- **Namespace**: `superset`
- **Chart**: `superset/superset` v0.15.4 — App v5.0.0
- **Déploiement**: Deployment avec **2 réplicas** (HA sur 2 workers)
- **HPA**: `superset-hpa` — min 2 / max 5 réplicas
- **Port**: 8088
- **Worker Celery**: 1 replica (tâches asynchrones)
- **Dépendances**: PostgreSQL (external), Redis (via Helm)

### 3. **Redis** (Cache)
- **Namespace**: `superset`
- **Type**: StatefulSet (`superset-redis-master`)
- **Port**: 6379
- **Rôle**: Cache distribué + broker Celery
- **Services**: `superset-redis-master` (ClusterIP) + `superset-redis-headless`

### 4. **PostgreSQL** (Standalone)
- **Emplacement**: Machine hôte (non containerisé)
- **Version**: 16.13
- **IP / Port**: `51.15.252.131:5432`
- **Bases de données**:
  - `superset_db` — métadonnées Superset + table `sales_demo`
- **Utilisateurs**:
  - `postgres` (admin)
  - `superset_user` (application)

### 5. **Services Kubernetes**
```
NAME                      TYPE        PORT(S)
superset                  NodePort    8088:30088/TCP
superset-redis-master     ClusterIP   6379/TCP
superset-redis-headless   ClusterIP   6379/TCP
```

### 6. **ConfigMaps & Secrets**
```yaml
# ConfigMap: Variables d'environnement non-sensibles
superset-config
  - SUPERSET_SECRET_KEY
  - DATABASE_URL pattern
  - etc.

# Secret: Credentials sensibles
superset-secret
  - PostgreSQL password
  - Redis password (optionnel)
  - API keys
```

## Flux de données

### Initialisation
```
1. User → Browser → Ingress (80)
2. Ingress → Superset Service (ClusterIP)
3. Superset Pod starts, connects to:
   - PostgreSQL (init DB migrations)
   - Redis (test connection)
4. Superset ready → Web interface
```

### Requête utilisateur
```
1. User request → Browser → Ingress
2. Ingress routing rule → Superset Service
3. Load Balancer chooses Pod (round-robin):
   - Pod 1: 50% requests
   - Pod 2: 50% requests
4. Pod executes query:
   - Check Redis cache (if exists, return)
   - Query PostgreSQL
   - Cache result in Redis
   - Return to user
5. Response → Browser
```

## Haute Disponibilité (HA)

### Deployment Strategy
- **Type**: Deployment with replicas: 2
- **Strategy**: RollingUpdate
  - maxSurge: 1 (1 pod additionnel pendant update)
  - maxUnavailable: 0 (toujours au moins 1 pod disponible)

### Service Discovery
```
Superset Pod 1 → superset.superset.svc.cluster.local:8088
Superset Pod 2 → superset.superset.svc.cluster.local:8088
Load Balancing: Round-robin automatique
```

### Pod Disruption Budget (optionnel avancé)
```yaml
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: superset-pdb
spec:
  minAvailable: 1
  selector:
    matchLabels:
      app: superset
```

## Persistance des données

### Superset Metadata
- **Stockage**: PostgreSQL (sur hôte)
- **Persistance**: Managed by PostgreSQL service
- **Backup**: Via pg_dump

### Redis Cache
- **Type**: In-Memory
- **Persistance**: Optional (RDB/AOF)
- **Pour ce déploiement**: Sans persistance (ephemeral)

### User-generated dashboards
- **Stockage**: PostgreSQL
- **Persistance**: Durée de vie de la base PostgreSQL

## Networking

### Namespace isolation
```
ingress-nginx    → Routes traffic
    ↓
superset         → Contains Superset + Redis
    │
    ├── Service: superset:8088
    ├── Service: redis:6379
    └── Pod interconnect via DNS
```

### DNS Service Discovery
```bash
# From Superset pod:
redis.superset.svc.cluster.local:6379
postgresql.default.svc.cluster.local:5432  (or via external reference)
```

### Port Mapping
```
Host Machine (51.15.252.131)      Kind Cluster
  :80   ───────────────────→  Ingress NGINX (ingress-nginx)
  :8088 ───────────────────→  NodePort 30088 → Superset:8088
  :5432 ───────────────────→  PostgreSQL (host, hors K8s)
```

## Security Considerations

### Network Policies (optionnel avancé)
```yaml
# Allow Ingress → Superset
# Allow Superset → Redis
# Allow Superset → PostgreSQL
# Deny: Everything else
```

### RBAC (Role-Based Access Control)
- Service Accounts par pod
- Minimal permissions per component
- Secrets encrypted at rest (etcd encryption)

### Secrets Management
```yaml
kind: Secret
metadata:
  name: superset-secrets
type: Opaque
stringData:
  DB_PASSWORD: "secure_password"
  SUPERSET_SECRET_KEY: "secret_key_for_encryption"
```

## Monitoring Hooks

### Liveness & Readiness Probes
```yaml
# Superset probes
livenessProbe:
  httpGet:
    path: /health
    port: 8088
  initialDelaySeconds: 30
  periodSeconds: 10

readinessProbe:
  httpGet:
    path: /
    port: 8088
  initialDelaySeconds: 10
  periodSeconds: 5
```

### Resource Monitoring
```bash
# CPU/Memory usage
kubectl top pods -n superset
kubectl top nodes

# Metrics Server required
```

## Scalability

### Horizontal Scaling
```bash
# Increase replicas
kubectl scale deployment superset -n superset --replicas=3
```

### Current limitations
- Single Ingress Controller
- Single Redis instance
- Single PostgreSQL instance (external)

Future improvements:
- Redis Cluster
- PostgreSQL Replication
- Multiple Ingress Controllers
