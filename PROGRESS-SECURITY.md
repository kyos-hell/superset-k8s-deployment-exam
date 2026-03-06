# Sécurité — Suivi des améliorations

> Contexte : test technique DevOps — Kind (pas de TLS). Objectif : démontrer une bonne pratique sécurité niveau cluster et pod sans casser le déploiement existant.

---

## Récapitulatif

| # | Point | Fichier cible | Statut |
|---|-------|--------------|--------|
| 1 | containerSecurityContext — supersetNode | `helm/values.yaml` | ✅ Fait |
| 2 | containerSecurityContext — supersetWorker | `helm/values.yaml` | ✅ Fait |
| 3 | PodDisruptionBudget — supersetNode activé | `helm/values.yaml` | ✅ Fait |
| 4 | Resource limits — supersetWorker | `helm/values.yaml` | ✅ Fait |
| 5 | Redis auth activée | `helm/values.yaml` | ✅ Fait |
| 6 | Secrets K8s dédiés (DB, Redis, AppKey, Admin) | `kubectl create secret` (manuel, hors git) | ✅ Fait |
| 7 | values.yaml sans secrets en clair | `helm/values.yaml` | ✅ Fait |
| 8 | ServiceAccount dédié + no token automount | `helm/values.yaml` | ✅ Fait |
| 9 | Ingress : rate-limiting annotations | `helm/values.yaml` | ✅ Fait |
| 10 | NetworkPolicy — Superset ↔ Redis isolé | `helm/values.yaml` → `extraManifests` | ✅ Fait |

---

## Détail des changements

---

### ✅ 1 & 2 — containerSecurityContext (supersetNode + supersetWorker)

**Problème actuel** : `containerSecurityContext: {}` — le container tourne sans restrictions système.

**Ce qu'on applique** :
```yaml
containerSecurityContext:
  allowPrivilegeEscalation: false
  capabilities:
    drop:
      - ALL
  readOnlyRootFilesystem: false  # doit rester false : Superset écrit dans /tmp et /app
  seccompProfile:
    type: RuntimeDefault
```

> `readOnlyRootFilesystem` reste `false` car le bootstrapScript de Superset écrit des fichiers au démarrage.

**Risque de casse** : faible — seulement restriction des syscalls.

---

### ✅ 3 — PodDisruptionBudget (supersetNode)

**Problème actuel** : `enabled: false` — rien ne protège les pods en cas de `kubectl drain` ou maintenance de nœud.

**Ce qu'on applique** :
```yaml
podDisruptionBudget:
  enabled: true
  minAvailable: 1
```

> Garantit qu'au moins 1 pod Superset reste disponible pendant une opération de maintenance. Cohérent avec nos 2 réplicas HA.

**Risque de casse** : aucun.

---

### ✅ 4 — Resource limits (supersetWorker)

**Problème actuel** : `resources: {}` sur le worker Celery — peut consommer toute la RAM disponible.

**Ce qu'on applique** :
```yaml
resources:
  limits:
    cpu: 500m
    memory: 768Mi
  requests:
    cpu: 100m
    memory: 256Mi
```

**Risque de casse** : faible — à surveiller si le worker fait des tâches lourdes.

---

### ✅ 5 — Redis auth

**Problème actuel** : `auth.enabled: false` — Redis accessible sans mot de passe dans le cluster.

**Ce qu'on applique** :
- `redis.auth.enabled: true`
- `redis.auth.password: <REDIS_PASSWORD>`
- `supersetNode.connections.redis_password: <REDIS_PASSWORD>`

> Les deux doivent être synchronisés sinon Superset/Celery ne peuvent plus se connecter à Redis.

**Risque de casse** : moyen — nécessite un `helm upgrade` propre, le pod Redis redémarre.

---

### ✅ 6 — NetworkPolicy

**Problème actuel** : aucune NetworkPolicy — tous les pods du namespace peuvent se parler librement.

**Ce qu'on crée** : `kubernetes/network-policy.yaml`

Règles :
- Superset (web + worker) peut accéder à Redis sur port 6379
- Redis n'accepte que les connexions venant de pods labelisés `app=superset` ou `app=superset-worker`
- Ingress-nginx peut accéder à Superset sur port 8088
- Tout autre trafic entrant vers Redis est bloqué

**Risque de casse** : moyen — si les labels ne correspondent pas exactement, la connexion Redis sera coupée. À vérifier avec `kubectl get pods --show-labels`.

---

### ✅ 7 — ServiceAccount dédié

**Problème actuel** : `serviceAccount.create: false` + `automountServiceAccountToken` non défini → les pods utilisent le ServiceAccount `default` avec token monté automatiquement.

**Ce qu'on applique** :
```yaml
serviceAccount:
  create: true
  annotations: {}
```

Et dans le ServiceAccount généré, on ajoute :
```yaml
automountServiceAccountToken: false
```

> Empêche un container compromis d'utiliser le token K8s pour appeler l'API du cluster.

**Risque de casse** : faible — Superset n'appelle pas l'API K8s directement.

---

### ✅ 8 — Ingress : rate-limiting

**Problème actuel** : aucune limite de requêtes sur l'Ingress — la page de login est exposable à du brute-force.

**Ce qu'on applique** :
```yaml
annotations:
  nginx.ingress.kubernetes.io/limit-rps: "20"
  nginx.ingress.kubernetes.io/limit-connections: "10"
```

**Risque de casse** : aucun en usage normal. Limite à 20 req/s par IP.

---

## Ce qu'on ne fait PAS (et pourquoi)

| Point | Raison |
|-------|--------|
| `runAsUser: 1000` | Le `bootstrapScript` fait `pip install` en root au démarrage — casse le déploiement sans image custom |
| TLS / HTTPS | Pas de certificat disponible dans ce contexte Kind/nip.io |
| Sealed Secrets / ESO | Overkill pour un test Kind — mais mentionné dans la doc comme bonne pratique prod |
| `db_pass` hors du values.yaml | Nécessiterait un Secret K8s pré-créé manuellement — documenté comme amélioration possible |

---

## Ordre d'exécution prévu

1. Modifier `helm/values.yaml` (points 1, 2, 3, 4, 5, 7, 8) → `helm upgrade`
2. Créer `kubernetes/network-policy.yaml` (point 6) → `kubectl apply`
3. Vérifier que tout fonctionne : pods Running, Redis accessible, Superset répond
4. Documenter dans `docs/08-SECURITE.md`
