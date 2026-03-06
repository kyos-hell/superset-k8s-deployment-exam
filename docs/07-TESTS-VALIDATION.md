# Phase 6: Tests & Validation

**Status**: ✅ Complété  
**Date**: 2026-03-06  
**Dépendances**: Phase 4 ✅ (Superset déployé), Phase 5 ✅ (Dashboard créé)

---

## Résumé des résultats

| Catégorie | Test | Résultat |
|-----------|------|----------|
| Kubernetes | Pods Superset Running | ✅ |
| Kubernetes | Haute disponibilité (nœuds distincts) | ✅ |
| Kubernetes | Service NodePort exposé | ✅ |
| Kubernetes | HPA configuré (scale-out/in) | ✅ |
| Cache | Redis répond (PING) | ✅ |
| Cache | Celery worker connecté à Redis | ✅ |
| Cache | Redis auth — rejet sans mot de passe | ✅ |
| Cache | Redis auth — accès avec mot de passe | ✅ |
| PostgreSQL | Connexion depuis les pods | ✅ |
| PostgreSQL | Données `sales_demo` accessibles | ✅ |
| Superset | Interface web accessible | ✅ |
| Superset | Dashboard chargé avec 5 charts | ✅ |

---

## Test 1 : État des pods Kubernetes

```bash
kubectl get pods -n superset
```

**Résultat** :
```
NAME                               READY   STATUS      RESTARTS   AGE
superset-6449454c-jvj66            1/1     Running     0          55m
superset-6449454c-wvhct            1/1     Running     0          56m
superset-init-db-tdgvh             0/1     Completed   0          56m
superset-redis-master-0            1/1     Running     0          56m
superset-worker-58bf8d5b44-w7mb8   1/1     Running     0          56m
```

**Analyse** :
- 2 pods web Superset en `Running` ✅
- Job `init-db` en `Completed` ✅ (normal — job d'initialisation one-shot)
- Redis master en `Running` ✅
- Celery worker en `Running` ✅

---

## Test 2 : Haute disponibilité

```bash
kubectl get pods -n superset -l app=superset -o wide
```

**Résultat** :
```
NAME                      READY   STATUS    RESTARTS   AGE   IP            NODE
superset-6449454c-jvj66   1/1     Running   0          55m   10.244.1.35   superset-cluster-worker
superset-6449454c-wvhct   1/1     Running   0          56m   10.244.2.72   superset-cluster-worker2
```

**Analyse** : Les 2 pods sont distribués sur des **nœuds différents** (`worker` et `worker2`). En cas de panne d'un nœud, l'autre pod continue de servir le trafic sans interruption ✅

---

## Test 3 : Services Kubernetes

```bash
kubectl get svc -n superset
```

**Résultat** :
```
NAME                      TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)          AGE
superset                  NodePort    10.111.220.91   <none>        8088:30088/TCP   53m
superset-redis-headless   ClusterIP   None            <none>        6379/TCP         53m
superset-redis-master     ClusterIP   10.97.22.129    <none>        6379/TCP         53m
```

**Analyse** :
- Service `superset` en **NodePort** → port `30088` accessible depuis l'extérieur ✅
- Service `superset-redis-master` en `ClusterIP` → Redis accessible en interne ✅
- Service `superset-redis-headless` → permet la découverte des nœuds Redis ✅

---

## Test 4 : Cache Redis

### 4.1 — Connectivité Redis (avec authentification)

```bash
# Avec mot de passe — doit répondre PONG
kubectl exec -n superset superset-redis-master-0 -- redis-cli -a "$REDIS_PASSWORD" ping
```

**Résultat** : `PONG` ✅

### 4.2 — Vérification du rejet sans mot de passe (sécurité)

```bash
# Sans mot de passe — doit être rejeté
kubectl exec -n superset superset-redis-master-0 -- redis-cli ping
```

**Résultat** : `NOAUTH Authentication required.` ✅

**Analyse** : Redis requiert une authentification. Toute tentative de connexion sans mot de passe est rejetée — confirme que `redis.auth.enabled: true` est bien actif.

### 4.3 — Celery worker connecté

```bash
kubectl exec -n superset superset-redis-master-0 -- redis-cli -a "$REDIS_PASSWORD" keys "*"
```

**Résultat** :
```
_kombu.binding.celery
_kombu.binding.celeryev
_kombu.binding.celery.pidbox
```

**Analyse** : Les bindings Kombu/Celery confirment que le **worker est bien enregistré sur Redis** comme broker de tâches asynchrones ✅

---

## Test 5 : Connexion PostgreSQL depuis les pods

### 5.1 — Variables d'environnement

```bash
kubectl exec -n superset \
  $(kubectl get pod -n superset -l app=superset -o jsonpath='{.items[0].metadata.name}') \
  -- bash -c "env | grep DB_"
```

**Résultat** :
```
DB_HOST=51.15.252.131
DB_PORT=5432
DB_USER=superset_user
DB_NAME=superset_db
DB_PASS=<DB_PASSWORD>
```

### 5.2 — Test TCP Python

```bash
kubectl exec -n superset \
  $(kubectl get pod -n superset -l app=superset -o jsonpath='{.items[0].metadata.name}') \
  -- bash -c 'python -c "import psycopg2; conn = psycopg2.connect(host=\"51.15.252.131\", port=5432, dbname=\"superset_db\", user=\"superset_user\", password=\"<DB_PASSWORD>\"); print(\"CONNEXION OK:\", conn.server_version); conn.close()"'
```

**Résultat** : `CONNEXION OK: 160013` → PostgreSQL **16.13** ✅

---

## Test 6 : Accès web Superset

| Champ | Valeur |
|-------|--------|
| URL | http://51.15.252.131:8088 |
| Login | `admin` |
| Mot de passe | `<ADMIN_PASSWORD>` |
| Statut | ✅ Accessible |

---

## Test 7 : Horizontal Pod Autoscaler (HPA)

Le script `scripts/05-test-hpa.sh` permet de valider le scale-out et scale-in automatique des pods Superset.

### Pré-requis

- `metrics-server` installé dans le cluster (requis par le HPA pour lire la consommation CPU/RAM)
- `supersetNode.autoscaling.enabled=true` dans le `values.yaml` Helm
- HPA `superset-hpa` présent dans le namespace `superset`

### Exécution

```bash
chmod +x scripts/05-test-hpa.sh
./scripts/05-test-hpa.sh
```

### Ce que fait le script

| Étape | Description |
|-------|-------------|
| **1. Pré-requis** | Vérifie que le HPA et `metrics-server` sont présents |
| **2. État initial** | Affiche le HPA et les pods avant la charge |
| **3. Génération de charge** | Lance **8 pods busybox** × **15 threads** = **120 requêtes simultanées** vers `/login/` et `/health` pendant 180 secondes |
| **4. Scale-out** | Surveille le HPA toutes les 5 secondes — s'arrête quand `maxReplicas` est atteint |
| **5. Scale-in** | Supprime les pods de charge et observe le retour au nombre minimal de réplicas (jusqu'à 5 min) |

### Vérification manuelle du HPA

```bash
# Voir l'état du HPA
kubectl get hpa -n superset

# Voir les métriques en temps réel
kubectl top pods -n superset
```

---

## Test 8 : Dashboard et données

- Dashboard **Demo Sales Dashboard** visible dans Superset ✅
- 5 charts chargés depuis la table `sales_demo` ✅
- Données PostgreSQL correctement requêtées ✅

---

## Conclusion

Tous les composants du déploiement sont **opérationnels et validés** :

- ✅ **PostgreSQL** sur machine hôte, accessible depuis le cluster
- ✅ **Kubernetes Kind** avec 3 nœuds (1 control-plane + 2 workers)
- ✅ **Apache Superset** déployé via Helm, 2 réplicas en HA
- ✅ **Redis** fonctionnel comme cache et broker Celery
- ✅ **Dashboard de démonstration** avec 5 charts interactifs
