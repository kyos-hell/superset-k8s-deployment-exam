# Phase 4: Déploiement Superset avec Helm - Values Personnalisé

**Status**: ✅ Complété  
**Date début**: Mars 2026  
**Dépendances**: Phase 1 ✅, Phase 2 ✅, Phase 3 ✅

---

## 🌐 Accès Superset

| Champ | Valeur |
|---|---|
| **URL publique (Ingress)** | http://superset.51.15.252.131.nip.io |
| **URL directe (NodePort)** | http://51.15.252.131:8088 |
| **Login** | `admin` |
| **Mot de passe** | `<ADMIN_PASSWORD>` |

> L'accès Ingress est rendu possible via **ingress-nginx** déployé dans le namespace `ingress-nginx`.
> Le DNS `nip.io` résout automatiquement vers l'IP publique `51.15.252.131`.
> Le NodePort `30088` permet un accès direct sans passer par l'Ingress.

---

## 📋 Résumé du values.yaml personnalisé

Le fichier `helm/superset-values-custom.yaml` est optimisé pour le test technique avec:

### ✅ Points clés

| Configuration | Valeur | Justification |
|--------------|--------|--------------|
| **PostgreSQL** | External (host) | Déjà installée manuellement |
| **Database** | superset_db | Créée en Phase 2 ✅ |
| **User** | superset_user | Créé en Phase 2 ✅ |
| **Password** | `<DB_PASSWORD>` | Configuré en Phase 2 ✅ |
| **Redis** | Enabled | Cache in-memory pour performance |
| **Replicas** | 2 | HA sur 2 workers différents |
| **Service Type** | NodePort | Accès direct port 30088 |
| **Port Public** | 8088 → 30088 | Exposé sur kubernetes host |
| **Admin User** | admin | Créé automatiquement au démarrage |
| **Admin Pass** | `<ADMIN_PASSWORD>` | Configuré dans values |

---

## 🚀 Étapes de déploiement

### Étape 1: Créer la Secret pour credentials PostgreSQL

```bash
kubectl create secret generic superset-secret \
  -n superset \
  --from-literal=POSTGRES_PASSWORD=<DB_PASSWORD> \
  --from-literal=SECRET_KEY=$(openssl rand -base64 42)

# Vérification
kubectl get secret -n superset superset-secret
```

**Résultat attendu**: `superset-secret created`

---

### Étape 2: Vérifier la connectivité PostgreSQL depuis le cluster

```bash
# Tester depuis une pod temporaire
kubectl run -it --rm debug --image=postgres:16 \
  -n superset -- psql \
  -h host.docker.internal \
  -U superset_user \
  -d superset_db \
  -c "SELECT version();"

# Mot de passe: <DB_PASSWORD>
```

**Résultat attendu**: Affiche la version PostgreSQL (16.13)

**⚠️ IMPORTANT**: Si `host.docker.internal` ne fonctionne pas:
- Remplacer par: `172.17.0.1` (adresse par défaut du host depuis le container)
- OU obtenir l'IP réelle du host avec: `hostname -I`

---

### Étape 3: Ajouter le repository Helm officiel Apache Superset

```bash
helm repo add superset https://apache.github.io/superset

# Mise à jour
helm repo update

# Vérification
helm search repo superset
```

**Résultat attendu**:
```
NAME                           CHART VERSION   APP VERSION
superset/superset              0.X.X           latest-dev
```

---

### Étape 4: Déployer Superset avec les values personnalisés

```bash
helm install superset \
  superset/superset \
  -n superset \
  -f helm/superset-values-custom.yaml \
  --create-namespace \
  --wait

# Suivre le déploiement
kubectl get pods -n superset -w
```

**Résultat réel obtenu** :
```
NAME       NAMESPACE   REVISION   STATUS     CHART              APP VERSION
superset   superset    1          deployed   superset-0.15.4    5.0.0
```

**État des pods** :
```
NAME                               READY   STATUS      RESTARTS
superset-6449454c-jvj66            1/1     Running     0
superset-6449454c-wvhct            1/1     Running     0
superset-init-db-tdgvh             0/1     Completed   0
superset-redis-master-0            1/1     Running     0
superset-worker-58bf8d5b44-w7mb8   1/1     Running     0
```

---

### Étape 5: Vérifier le déploiement

```bash
# Vérifier les pods
kubectl get pods -n superset

# Vérifier les services
kubectl get svc -n superset

# Vérifier les logs
kubectl logs -n superset -l app.kubernetes.io/name=superset --tail=50
```

**Résultat attendu**:
```
POD STATUS: Running (tous les pods verts)
SERVICE: superset    NodePort    8088:30088/TCP    Ready
LOGS: "Superset bootstrap completed!"
```

---

### Étape 6: Tester la connexion PostgreSQL depuis Superset

```bash
POD=$(kubectl get pod -n superset -l app=superset -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n superset $POD -- bash -c 'python -c "import psycopg2; conn = psycopg2.connect(host=\"51.15.252.131\", port=5432, dbname=\"superset_db\", user=\"superset_user\", password=\"<DB_PASSWORD>\"); print(\"CONNEXION OK:\", conn.server_version); conn.close()"'
```

**Résultat réel** : `CONNEXION OK: 160013` → PostgreSQL **16.13** ✅

---

## 🌐 Accès à Superset

### Via Ingress (méthode principale)

```
http://superset.51.15.252.131.nip.io
```

### Via NodePort (accès direct)

```
http://51.15.252.131:8088
```

**Identifiants** :
- **Username** : `admin`
- **Password** : `<ADMIN_PASSWORD>`

### Via port-forward (local)

```bash
kubectl port-forward -n superset svc/superset 8088:8088
# Puis: http://localhost:8088
```

---

## 🔧 Configuration PostgreSQL dans Superset

### Option 1: URI de connexion personnalisé

Éditer le ConfigMap Superset:

```bash
kubectl edit configmap superset -n superset
```

Ajouter dans `superset_config.py`:
```python
SQLALCHEMY_DATABASE_URI = "postgresql://superset_user:<DB_PASSWORD>@host.docker.internal:5432/superset_db"
```

### Option 2: Ajouter PostgreSQL comme Data Source dans l'UI

1. **Login**: http://51.15.252.131:8088 → admin / admin
2. **Menu**: Settings → Database Connections → + Database
3. **Sélectionner PostgreSQL** et remplir :
   - **Host**: `51.15.252.131`
   - **Port**: `5432`
   - **Database**: `superset_db`
   - **Username**: `superset_user`
   - **Password**: `<DB_PASSWORD>`
   - **Display Name**: `Demo PostgreSQL`
4. **Test Connection** ✅
5. **Save**

---

## 📊 Métriques & Validation

```bash
# Ressources utilisées
kubectl top pods -n superset
kubectl top nodes

# Logs Superset en temps réel
kubectl logs -f -n superset -l app.kubernetes.io/name=superset

# Logs Redis
kubectl logs -n superset -l app.kubernetes.io/name=redis --tail=20

# Événements du cluster
kubectl get events -n superset --sort-by='.lastTimestamp'
```

---

## ⚠️ Dépannage courants

### Problème 1: PostgreSQL connection refused

```bash
# Cause: host.docker.internal ne fonctionne pas dans ce Kind cluster

# Solution 1: Utiliser l'IP du host
POD=$(kubectl get pod -n superset -l app.kubernetes.io/name=superset -o jsonpath='{.items[0].metadata.name}')
kubectl exec -it -n superset $POD -- nc -zv 172.17.0.1 5432

# Solution 2: Mapper le port du host dans KIND-CONFIG.yaml
# (Déjà fait dans Phase 3 avec extraPortMappings)

# Solution 3: Utiliser le hostname du host depuis la pod
kubectl get svc -n kube-system -o jsonpath='{.items[0].status.loadBalancer.ingress[0].hostname}'
```

### Problème 2: Pod CrashLoopBackOff

```bash
# Vérifier les logs
kubectl logs -n superset <pod-name>

# Vérifier les ressources disponibles
kubectl describe node

# Vérifier PostgreSQL disponible
ping -c 1 host.docker.internal

# Redémarrer
kubectl delete pod -n superset <pod-name>
```

### Problème 3: Redis connection failed

```bash
# Vérifier Redis est running
kubectl get pod -n superset -l app.kubernetes.io/name=redis

# Vérifier logs Redis
kubectl logs -n superset <redis-pod>

# Redémarrer
helm upgrade superset superset/superset \
  -n superset \
  -f helm/superset-values-custom.yaml
```

---

## 📝 Notes de configuration

### ✅ Optimisations appliquées

1. **1 replica Superset**: Économise RAM (7.8Gi limité)
   - À passer à `replicaCount: 2` quand vous aurez plus de RAM

2. **Redis standalone**: Pas de clustering Redis
   - Suffit pour le cache, pas de HA needed

3. **Service NodePort**: Accès direct sans Ingress
   - Port: 30088 → host:8088

4. **PostgreSQL external**: Pas de pod PostgreSQL
   - Évite doublon, économise ressources
   - Connexion via host.docker.internal

5. **Liveliness & Readiness probes**: Configurés
   - Superset se restart automatiquement si non-responsive

### 🔐 Sécurité

⚠️ **Avant production**:

1. Changer le mot de passe admin:
   ```bash
   kubectl exec -it -n superset <superset-pod> -- \
     superset fab change-password --username admin
   ```

2. Configurer une SECRET_KEY robuste:
   ```bash
   kubectl set env deployment/superset \
     SECRET_KEY=$(openssl rand -base64 42) \
     -n superset
   ```

3. Activer SSL/TLS (Ingress):
   ```yaml
   # Dans values.yaml
   ingress:
     enabled: true
     tls:
       enabled: true
   ```

---

## ✅ Checklist de validation Phase 4

- [ ] Secret `superset-secret` créée
- [ ] PostgreSQL connection test réussi
- [ ] Helm repo `superset` ajouté
- [ ] Helm install `superset/superset` réussi
- [ ] Tous les pods Status: Running
- [ ] Service exposé en NodePort:30088
- [ ] Accès web: http://51.15.252.131:8088 ✅
- [ ] Login: admin / admin123 ✅
- [ ] PostgreSQL readable depuis Superset ✅
- [ ] Redis cache opérationnel ✅

---

## 📑 Fichiers impactés

| Fichier | Action |
|---------|--------|
| `helm/superset-values-custom.yaml` | ✅ Créé - Custom values |
| `PROGRESS.md` | À mettre à jour (Phase 4 done) |
| `README.md` | À mettre à jour (Accès Superset) |
| `docs/04-SUPERSET-HELM.md` | À mettre à jour (ce guide) |

---

## 📈 Haute Disponibilité : Metrics Server + HPA

### Pourquoi Metrics Server ?

Le **HorizontalPodAutoscaler (HPA)** de Kubernetes nécessite des métriques CPU/mémoire en temps réel pour décider de scaler. Sur KIND, `metrics-server` n'est pas installé par défaut — il faut l'ajouter manuellement.

### Installation de Metrics Server

```bash
# Installer metrics-server
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

# Patch obligatoire sur KIND (désactive la vérification TLS des kubelets)
kubectl patch deployment metrics-server -n kube-system \
  --type='json' \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'

# Attendre que metrics-server soit prêt
kubectl wait --namespace kube-system \
  --for=condition=ready pod \
  --selector=k8s-app=metrics-server \
  --timeout=60s
```

> **Pourquoi `--kubelet-insecure-tls` ?** Sur KIND, les noeuds utilisent des certificats auto-signés. Sans ce flag, metrics-server refuse de se connecter aux kubelets.

### Configuration du HPA dans values.yaml

```yaml
supersetNode:
  autoscaling:
    enabled: true
    minReplicas: 2
    maxReplicas: 5
    targetCPUUtilizationPercentage: 80
    targetMemoryUtilizationPercentage: 80
  resources:
    limits:
      cpu: 500m
      memory: 1Gi
    requests:
      cpu: 250m
      memory: 512Mi
```

> Les `resources.requests` sont **obligatoires** pour que le HPA puisse calculer les pourcentages d'utilisation. Sans eux, le HPA reste en état `unknown`.

### Vérification du HPA

```bash
kubectl get hpa -n superset
```

Résultat attendu :
```
NAME           REFERENCE             TARGETS           MINPODS   MAXPODS   REPLICAS   AGE
superset-hpa   Deployment/superset   3%/80%, 37%/80%   2         5         2          75s
```

- **TARGETS** : utilisation actuelle / seuil de déclenchement
- **REPLICAS** : nombre de pods actifs (scale automatiquement entre 2 et 5)

### Vérifier les métriques en temps réel

```bash
# Métriques par pod
kubectl top pods -n superset

# Métriques par noeud
kubectl top nodes
```

---

### 🧪 Test de charge HPA

Pour vérifier que le HPA scale réellement, on génère de la charge HTTP continue depuis l'intérieur du cluster, puis on observe le scale-out (montée) et le scale-in (descente).

#### Méthode rapide (one-liner)

```bash
# 1. Lancer 8 pods en parallèle, chacun avec 15 boucles concurrentes
#    → 120 requêtes simultanées vers /login/ (endpoint lourd)
for i in $(seq 0 7); do
  kubectl run hpa-load-${i} \
    --image=busybox:1.36 --restart=Never -n superset \
    --command -- /bin/sh -c \
    "for t in \$(seq 1 15); do
       (while true; do
         wget -q -O /dev/null --timeout=3 http://superset.superset.svc.cluster.local:8088/login/ 2>/dev/null
         wget -q -O /dev/null --timeout=3 http://superset.superset.svc.cluster.local:8088/health  2>/dev/null
       done) &
     done; wait" 2>/dev/null &
done; wait

# 2. Observer le HPA en temps réel (dans un 2e terminal)
kubectl get hpa superset-hpa -n superset -w

# 3. Métriques CPU par pod
kubectl top pods -n superset

# 4. Arrêter toute la charge
for i in $(seq 0 7); do
  kubectl delete pod hpa-load-${i} -n superset --ignore-not-found --grace-period=0
done
```

> **Pourquoi `/login/` ?** L'endpoint `/health` retourne juste `"OK"` sans toucher Python/Jinja/DB.
> `/login/` force un rendu de template complet et une lecture DB → beaucoup plus de CPU.
>
> **Délais attendus :**
> - Scale-out : ~60–90 s après dépassement du seuil CPU (80 %)
> - Scale-in : ~5 min après retour à la normale (cooldown Kubernetes par défaut)

#### Méthode automatisée (script complet)

Le script `scripts/05-test-hpa.sh` orchestre l'ensemble :
1. Vérifie la présence du HPA et de metrics-server
2. Lance **8 pods × 15 threads** (120 requêtes simultanées)
3. Affiche l'état du HPA toutes les 5 s pendant 3 min
4. Stoppe la charge et attend le scale-in
5. Affiche l'état final

```bash
chmod +x scripts/05-test-hpa.sh
./scripts/05-test-hpa.sh
```

Résultat attendu lors du scale-out :
```
NAME           REFERENCE    TARGETS         MIN   MAX   REPLICAS
superset-hpa   superset     82%/80%         2     5     4
```

Résultat attendu après scale-in :
```
NAME           REFERENCE    MIN   MAX   REPLICAS
superset-hpa   superset     2     5     2
```

---

## 🎯 Prochaine étape

**Phase 5**: Créer un dashboard de démo avec données PostgreSQL
- Ajouter table de démo
- Importer données
- Créer visualisations
- Assembler dashboard

---

**À exécuter**: Commande par commande, avec vérification à chaque étape ✅
helm rollback superset -n superset
```

## 12. Supprimer la release Helm

```bash
helm uninstall superset -n superset
```

---

## Architecture avec Helm

```
Helm Chart: superset (Apache official)
    │
    ├── Superset Deployment (2 replicas)
    │   ├── Container Superset
    │   ├── Environment: PostgreSQL, Redis
    │   └── Service ClusterIP
    │
    ├── Redis Deployment (si enabled: true)
    │   ├── Container Redis
    │   └── Service ClusterIP
    │
    ├── ConfigMap (for config files)
    ├── Secret (for credentials)
    ├── Ingress (for public access)
    └── ServiceAccount/RBAC
```

---

## Avantages de Helm pour Superset

✅ Chart officiel maintenu par Apache
✅ Gestion simple des versions
✅ Mises à jour faciles (`helm upgrade`)
✅ Rollback en cas de problème
✅ Réutilisable dans d'autres environnements
✅ Configuration centralisée (values.yaml)
✅ Inclut tous les helpers Kubernetes

---

## Troubleshooting

### Pod Superset reste en CrashLoopBackOff
```bash
# Vérifier les logs
kubectl logs -n superset deployment/superset-superset --tail=50

# Vérifier la description du pod
kubectl describe pod -n superset <pod-name>
```

### Erreur connexion PostgreSQL
```bash
# Vérifier que PostgreSQL est accessible depuis le cluster
kubectl exec -it -n superset <superset-pod> -- bash
psql -h postgresql.default.svc.cluster.local -U superset_user -d superset_db
```

### Redis ne se connecte pas
```bash
# Vérifier Redis
kubectl logs -n superset deployment/superset-redis-master
kubectl exec -it -n superset superset-redis-master-0 -- redis-cli PING
```

### Ingress ne fonctionne pas
```bash
# Vérifier l'Ingress Controller
kubectl get ing -n superset -o wide
kubectl describe ing -n superset superset

# Vérifier NGINX Ingress
kubectl logs -n ingress-nginx -f
```

---


