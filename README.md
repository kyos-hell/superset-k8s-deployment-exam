# Apache Superset on Kubernetes

> Déploiement d'Apache Superset sur un cluster Kubernetes Kind, avec PostgreSQL standalone, cache Redis, haute disponibilité et dashboard de démonstration.

---

## 📍 Accès rapide (pour l'examinateur)

| | |
|---|---|
| **URL Superset** | http://51.15.252.131:8088 |
| **URL Ingress** | http://superset.51.15.252.131.nip.io |
|**Dashboard** | http://51.15.252.131:8088/dashboard/list |
| **Serveur SSH** | `ssh root@51.15.252.131` (clé fournie) |

---

## 📝 Table des matières

1. [Objectif du projet](#-objectif-du-projet)
2. [Choix techniques et justifications](#-choix-techniques-et-justifications)
3. [Architecture](#-architecture)
4. [Environnement](#-environnement)
5. [Statut du projet](#-statut-du-projet)
6. [Sécurité](#-sécurité)
7. [Documentation](#-documentation)
8. [Utilisation](#-utilisation)
9. [Maintenance & Logs](#-maintenance--logs)

---

## 🎯 Objectif du projet

Ce projet répond au test technique DevOps dont les exigences sont :

1. **Installer PostgreSQL** directement sur la machine hote (sans Docker ni Kubernetes)
2. **Installer un cluster Kubernetes** (Minikube ou Kind)
3. **Déployer Apache Superset** sur Kubernetes avec :
   - Base de métadonnées sur PostgreSQL
   - Accessible sur Internet via un port public
   - Haute disponibilité pour la partie web
   - Système de cache fonctionnel
   - Un tableau de bord créé à partir d'un jeu de données de démonstration
4. **Documenter** l'ensemble des travaux

---

## 🔧 Choix techniques et justifications

### 1. Kind (Kubernetes in Docker) — plutôt que Minikube

| Critère | Kind | Minikube |
|---------|------|----------|
| Multi-nodes | ✅ Natif | ✔ Partiel |
| HA réaliste | ✅ Workers distincts | ❌ 1 node par défaut |
| Contrôle fin du cluster | ✅ YAML config | ❌ Limité |
| Production-like | ✅ Proche | ❌ Plus jouet |
| Consommation RAM | ✅ Faible | ❌ Plus lourd |

**Kind** a été choisi car il permet de créer un cluster **multi-nodes réaliste** (1 control-plane + 2 workers) sur une seule machine, ce qui est indispensable pour valider la haute disponibilité avec des pods distribués sur des nœuds physiquement différents.

---

### 2. Helm (chart officiel Apache Superset) — plutôt que des manifests bruts

- Le chart officiel `superset/superset` inclut **tous les composants** (web, worker Celery, Redis, init-db, HPA, PDB) en une seule commande
- La personnalisation via `values.yaml` est **déclarative** et verscionnable
- Les mises à jour futures se font avec `helm upgrade` sans risque de régression
- Le chart gère nativement l'init de la DB, la création de l'admin, et les migrations Alembic

---

### 3. PostgreSQL standalone (machine hôte) — tel qu'exigé

PostgreSQL est installé **directement sur la machine Ubuntu**, hors Docker et hors Kubernetes, comme l'impose le test technique. Ce choix a l'avantage :
- Données **persistantes indépendamment** du cycle de vie du cluster
- Performances maximales (pas de surcouche réseau containerisée)
- Accès depuis les pods via l'IP publique `51.15.252.131:5432`

---

### 4. Redis (via Helm, pod Kubernetes)

Redis est déployé **dans le cluster** via le chart Superset en tant que StatefulSet. Il remplit deux rôles :
- **Cache de requêtes** Superset (`CACHE_CONFIG`)
- **Broker de messages** pour Celery (tâches asynchrones comme les exports, les alerts)

---

### 5. NodePort + Ingress nginx — double mode d'accès

- **NodePort 30088** : accès direct `51.15.252.131:8088`, simple et fiable sans dépendance DNS
- **Ingress nginx** : accès via `superset.51.15.252.131.nip.io` avec routage HTTP propre
- **nip.io** : service DNS wildcard gratuit qui résout `*.51.15.252.131.nip.io` vers l'IP — zéro configuration DNS requise

---

### 6. Haute disponibilité — 2 réplicas sur 2 nodes distincts

```
superset-6449454c-jvj66  → superset-cluster-worker   (10.244.1.35)
superset-6449454c-wvhct  → superset-cluster-worker2  (10.244.2.72)
```

Les pods sont **schedulerés sur des nœuds différents** car le cluster Kind dispose de 2 workers. En cas de panne d'un nœud, l'autre continue de servir le trafic sans interruption.

En complément, un **HPA (HorizontalPodAutoscaler)** est configuré pour scaler automatiquement entre 2 et 5 réplicas selon la charge CPU/mémoire.

---

## 🏗️ Architecture

```
                         Internet
                             │
                    ┌────────┴────────┐
                    │                 │
              :8088 (NodePort)   :80 (Ingress nip.io)
                    │                 │
                    └────────┬────────┘
                             │
          ┌──────────────────┼──────────────────┐
          │    Kubernetes Cluster (Kind)         │
          │                  │                  │
          │   ┌──────────────┼──────────────┐   │
          │   │              │              │   │
          │  [worker]      [worker2]        │   │
          │  Superset      Superset         │   │
          │  Pod 1         Pod 2            │   │
          │  (10.244.1.35) (10.244.2.72)    │   │
          │        │HPA: 2→5 replicas│      │   │
          │        └────────┬────────┘      │   │
          │                 │               │   │
          │         ┌───────┴────────┐      │   │
          │         │                │      │   │
          │      [Redis]       [Celery       │   │
          │    StatefulSet      Worker]      │   │
          │    (Cache +         (Async       │   │
          │     Broker)          Tasks)      │   │
          └─────────────────────────────────┘
                             │
                    51.15.252.131:5432
                    PostgreSQL 16.13
                    (Machine hôte — hors K8s)
```

| Composant | Déploiement | Rôle |
|-----------|------------|------|
| **Superset web** | 2 pods HA (Helm) | Interface utilisateur (port 8088) |
| **Celery worker** | 1 pod (Helm) | Tâches asynchrones |
| **Redis** | StatefulSet (Helm) | Cache SQL + Broker Celery |
| **PostgreSQL** | Machine hôte | Base de métadonnées Superset |
| **Ingress nginx** | DaemonSet | Routage HTTP (nip.io) |
| **HPA** | superset-hpa | Autoscaling 2→5 pods |

---

## ⚙️ Environnement

| Composant | Version | Notes |
|-----------|---------|-------|
| OS | Ubuntu 24.04 LTS | Scaleway (51.15.252.131) |
| Docker | 29.3.0 | Runtime pour Kind |
| Kind | v0.20.0 | Cluster Kubernetes local |
| Kubernetes | v1.27.3 | 3 nœuds (1 CP + 2 workers) |
| kubectl | v1.35.2 | Client CLI K8s |
| Helm | v3.20.0 | Déploiement Superset |
| PostgreSQL | 16.13 | Machine hôte (hors K8s) |
| Redis | 7.x | Pod Kubernetes via Helm |
| Apache Superset | 5.0.0 (chart 0.15.4) | 2 réplicas HA |

---

## 📊 Statut du projet

> Toutes les phases sont complétées. Voir [PROGRESS.md](PROGRESS.md) pour le détail.

| Phase | Étape | Documentation | Statut |
|-------|-------|---------------|--------|
| **1** | Installation des dépendances | [01-SETUP.md](docs/01-SETUP.md) | ✅ |
| **2** | Installation PostgreSQL | [02-POSTGRES.md](docs/02-POSTGRES.md) | ✅ |
| **3** | Création cluster Kind | [03-KUBERNETES.md](docs/03-KUBERNETES.md) | ✅ |
| **4** | Déploiement Superset Helm | [04-SUPERSET-HELM.md](docs/04-SUPERSET-HELM.md) | ✅ |
| **5** | Dashboard de démonstration | [06-DASHBOARD-DEMO.md](docs/06-DASHBOARD-DEMO.md) | ✅ |
| **6** | Tests & Validation | [07-TESTS-VALIDATION.md](docs/07-TESTS-VALIDATION.md) | ✅ |
| **7** | Documentation finale | [INDEX.md](docs/INDEX.md) | ✅ |
| **8** | Améliorations sécurité | [08-SECURITE.md](docs/08-SECURITE.md) | ✅ |

---

## 🔒 Sécurité

Des améliorations de sécurité ont été apportées au-delà des exigences du test, pour démontrer les bonnes pratiques Kubernetes. Voir [docs/08-SECURITE.md](docs/08-SECURITE.md) pour le détail complet.

| Point | Implémentation | Statut |
|-------|--------------|--------|
| `containerSecurityContext` (Node + Worker) | `allowPrivilegeEscalation: false`, `capabilities: drop: ALL`, `seccompProfile: RuntimeDefault` | ✅ |
| PodDisruptionBudget | `minAvailable: 1` sur supersetNode | ✅ |
| Resource limits Worker Celery | 500m CPU / 768Mi RAM | ✅ |
| ServiceAccount dédié | `superset` SA créé, `automountServiceAccountToken: false` | ✅ |
| Ingress rate-limiting | 20 req/s, 10 connexions max par IP | ✅ |
| Redis authentification | Mot de passe Redis activé, injecté via Secret K8s | ✅ |
| Secrets K8s dédiés | DB, Redis, AppKey créés manuellement (hors git) | ✅ |
| NetworkPolicy | Isolation réseau Superset ↔ Redis (via `extraManifests` dans `values.yaml`) | ✅ |

---

## 📚 Documentation

| Fichier | Description |
|---------|-------------|
| [docs/01-SETUP.md](docs/01-SETUP.md) | Installation Docker, kubectl, Kind, Helm |
| [docs/02-POSTGRES.md](docs/02-POSTGRES.md) | Setup PostgreSQL standalone sur machine hôte |
| [docs/03-KUBERNETES.md](docs/03-KUBERNETES.md) | Création cluster Kind (3 nœuds) |
| [docs/04-SUPERSET-HELM.md](docs/04-SUPERSET-HELM.md) | Déploiement Apache Superset via Helm |
| [docs/05-ARCHITECTURE.md](docs/05-ARCHITECTURE.md) | Architecture détaillée et diagrammes |
| [docs/06-DASHBOARD-DEMO.md](docs/06-DASHBOARD-DEMO.md) | Création du jeu de données et dashboard |
| [docs/07-TESTS-VALIDATION.md](docs/07-TESTS-VALIDATION.md) | Résultats des tests et validation |
| [docs/08-SECURITE.md](docs/08-SECURITE.md) | Améliorations sécurité Kubernetes |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Résolution de problèmes courants |

## 🛠️ Utilisation

### Accéder à Superset

```bash
# Via NodePort (méthode principale)
http://51.15.252.131:8088

# Via port-forwarding (alternative locale)
kubectl port-forward -n superset svc/superset 8088:8088
# Puis: http://localhost:8088
```

### Identifiants par défaut

- **Username**: `admin`
- **Password**: `<ADMIN_PASSWORD>` *(défini dans `init.adminUser.password` du values.yaml)*

### Ajouter une source de données

1. **Settings → Database Connections → + Database**
2. Sélectionner **PostgreSQL**
3. Configuration :
   - Host: `51.15.252.131`
   - Port: `5432`
   - Database: `superset_db`
   - Username: `superset_user`
   - Password: `<DB_PASSWORD>` *(voir Secret K8s `superset-postgres-credentials`)*
4. **Test Connection** → **Connect**

Voir [docs/06-DASHBOARD-DEMO.md](docs/06-DASHBOARD-DEMO.md) pour le guide complet.

## 🔧 Maintenance & Logs

### Logs

```bash
# Logs Superset (tous les pods)
kubectl logs -n superset -l app=superset --tail=50

# Logs Redis
kubectl logs -n superset superset-redis-master-0 --tail=20

# Logs Worker Celery
kubectl logs -n superset -l app=superset-worker --tail=20
```

### Santé du cluster

```bash
# Pods en cours
kubectl get pods -n superset -o wide

# HPA (autoscaling)
kubectl get hpa -n superset

# Événements récents
kubectl get events -n superset --sort-by='.lastTimestamp'
```

## ⚠️ Troubleshooting

Voir [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) pour la liste complète.

### Superset ne démarre pas

```bash
# 1. Vérifier les logs
kubectl logs -n superset -l app=superset --tail=50

# 2. Vérifier les événements
kubectl get events -n superset --sort-by='.lastTimestamp'

# 3. Vérifier la connexion PostgreSQL depuis le pod
POD=$(kubectl get pod -n superset -l app=superset -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n superset $POD -- bash -c 'python -c "import psycopg2; conn = psycopg2.connect(host=\"51.15.252.131\", port=5432, dbname=\"superset_db\", user=\"superset_user\", password=\"<DB_PASSWORD>\"); print(\"OK\", conn.server_version); conn.close()"'
```

---

## 📁 Structure du projet

```
superset-k8s-deployment/
├── README.md
├── PROGRESS.md
├── PROGRESS-SECURITY.md
├── KIND-CONFIG.yaml
├── scripts/
│   └── 05-test-hpa.sh
├── helm/
│   ├── Chart.yaml
│   ├── values.yaml               # Secrets injectés via Secrets K8s
│   └── templates/
├── kubernetes/
│   └── # NOTE : les Secrets K8s ne sont PAS dans git
│       # Voir docs/08-SECURITE.md — section 8 pour les créer manuellement
└── docs/
    ├── INDEX.md
    ├── 01-SETUP.md
    ├── 02-POSTGRES.md
    ├── 03-KUBERNETES.md
    ├── 04-SUPERSET-HELM.md
    ├── 05-ARCHITECTURE.md
    ├── 06-DASHBOARD-DEMO.md
    ├── 07-TESTS-VALIDATION.md
    ├── 08-SECURITE.md
    └── TROUBLESHOOTING.md
```

---

## License

MIT — Voir [LICENSE](LICENSE)
