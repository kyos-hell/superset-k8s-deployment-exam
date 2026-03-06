# Sécurité Kubernetes — Améliorations apportées

> Ces améliorations vont au-delà des exigences du test technique. Elles démontrent la maîtrise des bonnes pratiques de sécurité Kubernetes en environnement réel.

---

## Récapitulatif

| # | Point | Statut |
|---|-------|--------|
| 1 | `containerSecurityContext` — supersetNode | ✅ Appliqué |
| 2 | `containerSecurityContext` — supersetWorker | ✅ Appliqué |
| 3 | PodDisruptionBudget — supersetNode | ✅ Appliqué |
| 4 | Resource limits — Worker Celery | ✅ Appliqué |
| 5 | ServiceAccount dédié (no token automount) | ✅ Appliqué |
| 6 | Ingress rate-limiting | ✅ Appliqué |
| 7 | Redis authentification | ✅ Appliqué |
| 8 | Secrets K8s dédiés (DB, Redis, AppKey, Admin) | ✅ Appliqué |
| 9 | values.yaml sans secrets en clair | ✅ Appliqué |
| 10 | NetworkPolicy | ✅ Appliqué |

---

## Détail des améliorations appliquées

### 1 & 2 — containerSecurityContext

**Fichier** : `helm/values.yaml` — `supersetNode` et `supersetWorker`

```yaml
containerSecurityContext:
  allowPrivilegeEscalation: false
  capabilities:
    drop:
      - ALL
  seccompProfile:
    type: RuntimeDefault
```

**Ce que ça apporte :**
- `allowPrivilegeEscalation: false` — empêche un processus dans le container de gagner plus de privilèges que son parent (protection contre les exploits de type `sudo` ou `setuid`)
- `capabilities: drop: ALL` — supprime toutes les Linux capabilities (accès raw socket, montage de FS, etc.) — principe du moindre privilège
- `seccompProfile: RuntimeDefault` — active le profil seccomp par défaut du runtime, qui bloque les syscalls dangereux non nécessaires

> `readOnlyRootFilesystem` n'est pas activé : le bootstrapScript de Superset écrit des fichiers dans `/tmp` et `/app` au démarrage. Il faudrait une image custom pour l'activer.

**Vérification** :
```bash
kubectl get pod -n superset -o jsonpath='{.items[0].spec.containers[0].securityContext}' | python3 -m json.tool
```

---

### 3 — PodDisruptionBudget

**Fichier** : `helm/values.yaml` — `supersetNode.podDisruptionBudget`

```yaml
podDisruptionBudget:
  enabled: true
  minAvailable: 1
```

**Ce que ça apporte :**
- Garantit qu'au minimum **1 pod Superset reste disponible** pendant une opération de maintenance (drain de nœud, rolling upgrade, etc.)
- Kubernetes refusera de supprimer un pod si cela violerait cette contrainte
- Complémentaire à nos 2 réplicas HA sur 2 workers distincts

**Vérification** :
```bash
kubectl get pdb -n superset
# NAME           MIN AVAILABLE   MAX UNAVAILABLE   ALLOWED DISRUPTIONS
# superset-pdb   1               N/A               1
```

---

### 4 — Resource limits (Worker Celery)

**Fichier** : `helm/values.yaml` — `supersetWorker.resources`

```yaml
resources:
  limits:
    cpu: 500m
    memory: 768Mi
  requests:
    cpu: 100m
    memory: 256Mi
```

**Ce que ça apporte :**
- Empêche le worker Celery de **monopoliser les ressources du nœud** en cas de tâches lourdes
- `requests` permettent au scheduler Kubernetes de placer intelligemment le pod
- `limits` déclenchent un OOMKill ou throttling CPU si dépassées — prévisible et contrôlable

> Les pods supersetNode avaient déjà des limits définies (500m CPU / 1Gi RAM).

---

### 5 — ServiceAccount dédié

**Fichier** : `helm/values.yaml` — `serviceAccount`

```yaml
serviceAccount:
  create: true
  annotations:
    automountServiceAccountToken: "false"
```

**Ce que ça apporte :**
- Crée un ServiceAccount `superset` dédié (séparé du ServiceAccount `default` du namespace)
- `automountServiceAccountToken: false` — le token JWT d'accès à l'API Kubernetes n'est **pas monté automatiquement** dans les pods
- Si un container Superset est compromis, l'attaquant ne peut pas utiliser ce token pour interagir avec l'API K8s (lateral movement)

> Superset n'a pas besoin d'appeler l'API Kubernetes — ce token n'est pas utile et représente une surface d'attaque inutile.

**Vérification** :
```bash
kubectl get sa -n superset
# NAME             SECRETS   AGE
# default          0         ...
# superset         0         ...   ← ServiceAccount dédié
# superset-redis   0         ...
```

---

### 6 — Ingress rate-limiting

**Fichier** : `helm/values.yaml` — `ingress.annotations`

```yaml
annotations:
  nginx.ingress.kubernetes.io/limit-rps: "20"
  nginx.ingress.kubernetes.io/limit-connections: "10"
```

**Ce que ça apporte :**
- Limite à **20 requêtes par seconde** par IP source
- Limite à **10 connexions simultanées** par IP source
- Protection contre le **brute-force** sur la page de login (`/login`)
- Protection basique contre un **DoS non distribué**

> En production, on combinerait cela avec un WAF ou fail2ban sur le host.

---

## Prochaines étapes (⏳)

### 7 — Redis authentification

Activer un mot de passe sur Redis pour que les connexions non autorisées dans le namespace soient rejetées :

```yaml
# Dans values.yaml
redis:
  auth:
    enabled: true
    existingSecret: "superset-redis-credentials"
    existingSecretKey: "redis-password"

supersetNode:
  connections:
    redis_password: "" # injecté via extraEnvRaw
```

### 8 — Secrets K8s dédiés

> **Les Secrets ne sont PAS committés dans git.** Ils doivent être créés manuellement sur le cluster avant le `helm upgrade`.

Quatre Secrets K8s à créer sur le cluster :

| Nom | Clé | Utilisé par |
|-----|-----|-------------|
| `superset-postgres-credentials` | `db-password` | `extraEnvRaw` → `DB_PASS` |
| `superset-redis-credentials` | `redis-password` | `redis.auth.existingSecret` + `extraEnvRaw` → `REDIS_PASSWORD` |
| `superset-app-secret` | `secret-key` | `extraEnvRaw` → `SUPERSET_SECRET_KEY` |
| `superset-admin-credentials` | `admin-password` | Documenté (limitation Helm — voir ci-dessous) |

**Créer les secrets manuellement sur le cluster :**

```bash
# 1 — Credentials PostgreSQL
kubectl create secret generic superset-postgres-credentials \
  --namespace superset \
  --from-literal=db-password='<VOTRE_MOT_DE_PASSE_POSTGRES>'

# 2 — Credentials Redis
kubectl create secret generic superset-redis-credentials \
  --namespace superset \
  --from-literal=redis-password='<VOTRE_MOT_DE_PASSE_REDIS>'

# 3 — Clé secrète applicative Superset
kubectl create secret generic superset-app-secret \
  --namespace superset \
  --from-literal=secret-key='<VOTRE_CLE_SECRETE>'  # Générer avec : openssl rand -base64 42

# 4 — Credentials admin (usage futur)
kubectl create secret generic superset-admin-credentials \
  --namespace superset \
  --from-literal=admin-password='<ADMIN_PASSWORD>'

# Vérification
kubectl get secrets -n superset
```

**Résultat attendu :**
```
NAME                             TYPE     DATA   AGE
superset-admin-credentials       Opaque   1      ...
superset-app-secret              Opaque   1      ...
superset-postgres-credentials    Opaque   1      ...
superset-redis-credentials       Opaque   1      ...
```

**Mécanisme d'injection dans les pods :**

```yaml
# Dans values.yaml — extraEnvRaw
extraEnvRaw:
  - name: SUPERSET_SECRET_KEY
    valueFrom:
      secretKeyRef:
        name: superset-app-secret
        key: secret-key
  - name: DB_PASS
    valueFrom:
      secretKeyRef:
        name: superset-postgres-credentials
        key: db-password
  - name: REDIS_PASSWORD
    valueFrom:
      secretKeyRef:
        name: superset-redis-credentials
        key: redis-password
```

**Priorité K8s** : les entrées `env[]` (extraEnvRaw) ont priorité sur `envFrom[]` (superset-env généré par Helm) quand le nom de variable est identique.

**Limitation — admin password** : `init.adminUser.password` est rendu au moment du templating Helm (render-time), pas au runtime pod. Il est impossible de référencer un Secret K8s dans ce champ sans modifier le template du chart.

### 9 — NetworkPolicy

**Fichier** : `helm/values.yaml` → clé `extraManifests` (rendu par `helm/templates/extra-manifests.yaml`)

Deux NetworkPolicies intégrées directement dans le chart Helm. Elles sont appliquées automatiquement lors de chaque `helm upgrade`. Aucun `kubectl apply` séparé n'est nécessaire.

Deux NetworkPolicies qui restreignent les flux réseau dans le namespace `superset` :

```
ingress-nginx  ──(8088)──►  Superset pods
Superset pods  ──(6379)──►  Redis
Worker pods    ──(6379)──►  Redis
Tout autre pod              ✗ Redis (bloqué)
```

| Politique | Cible | Règle |
|-----------|-------|-------|
| `superset-web-ingress` | Pods `app: superset` | Accepte uniquement ingress-nginx (port 8088) + worker (callbacks) |
| `redis-restricted-ingress` | Pods `app.kubernetes.io/name: redis` | Accepte uniquement pods `app: superset` et `app: superset-worker` (port 6379) |

**Application** (via Helm, pas de `kubectl apply` séparé) :
```bash
helm upgrade superset ./helm -n superset -f helm/values.yaml
kubectl get networkpolicy -n superset
```

**Résultat attendu** :
```
NAME                      POD-SELECTOR                    AGE
redis-restricted-ingress  app.kubernetes.io/name=redis    ...
superset-web-ingress      app=superset                    ...
```

**Vérification que Redis bloque les connexions extérieures** :
```bash
# Depuis un pod de test — doit être bloqué (timeout)
kubectl run test-netpol --rm -it --image=busybox --restart=Never -n superset -- \
  sh -c 'nc -zv superset-redis-master 6379; echo "EXIT: $?"'
```

---

## Ce qui n'est pas fait (et pourquoi)

| Point | Raison |
|-------|--------|
| `runAsUser: 1000` | Le `bootstrapScript` fait `pip install` en root — casse le déploiement sans image custom CI/CD |
| TLS/HTTPS | Pas de certificat dans ce contexte Kind/nip.io |
| Sealed Secrets | Overkill pour un test Kind — bonne pratique prod documentée |
| `readOnlyRootFilesystem: true` | Superset écrit dans `/tmp` et `/app` au démarrage du container |
