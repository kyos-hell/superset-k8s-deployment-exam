# Troubleshooting - Déploiement Apache Superset sur KIND

Ce document recense les problèmes rencontrés lors du déploiement et leurs solutions.

---

## Problème 1 : `ErrImagePull` — Image Redis introuvable

### Symptôme

```
superset-redis-master-0   0/1   ErrImagePull   0   36s
```

```
Failed to pull image "docker.io/bitnami/redis:7.0.10-debian-11-r4": 
docker.io/bitnami/redis:7.0.10-debian-11-r4: not found
```

### Cause

Le chart bitnami/redis en version `17.9.4` référence l'image `bitnami/redis:7.0.10-debian-11-r4` qui a été supprimée de Docker Hub par Bitnami.  
De plus, les dépendances Helm (`charts/`) n'étaient pas téléchargées, ce qui empêchait les overrides du `values.yaml` de prendre effet.

### Solution

**1. Télécharger les dépendances Helm :**

```bash
cd /root/superset-k8s-deployment/helm
helm dependency update
```

**2. Mettre à jour l'image Redis dans `values.yaml` :**

```yaml
redis:
  image:
    registry: docker.io
    repository: bitnami/redis
    tag: latest
    pullPolicy: IfNotPresent
```

**3. Pré-charger l'image dans les noeuds KIND (pas d'accès direct à Docker Hub depuis les noeuds) :**

```bash
# Pull en forçant l'architecture linux/amd64
docker pull --platform linux/amd64 bitnami/redis:latest

# Exporter en tar pour contourner le problème multi-architecture
docker save bitnami/redis:latest -o /tmp/redis.tar

# Injecter dans chaque noeud KIND
for node in superset-cluster-control-plane superset-cluster-worker superset-cluster-worker2; do
  docker exec -i $node ctr --namespace=k8s.io images import --snapshotter=overlayfs - < /tmp/redis.tar
done

# Nettoyer
rm /tmp/redis.tar
```

> **Note** : `kind load docker-image` échoue avec les images multi-architecture à cause d'une incompatibilité de digest. L'import via `ctr` avec un tar est la méthode fiable.

---

## Problème 2 : `No space left on device` lors du pull de l'image Superset

### Symptôme

```
failed to extract layer: write /var/lib/containerd/.../headless_shell: 
no space left on device: unknown
```

### Cause

L'image `apache/superset:5.0.0` est très volumineuse (inclut Playwright/Chromium). Le disque de la machine hôte était plein à **100%** (`/dev/sda1: 17G 17G 0 100%`).

### Solution

Supprimer les images Docker inutilisées pour libérer de l'espace :

```bash
docker image prune -af
```

Vérifier l'espace disponible :

```bash
df -h
```

> Un minimum de **5 GB libres** est recommandé avant de déployer Superset.

---

## Problème 3 : `ModuleNotFoundError: No module named 'psycopg2'`

### Symptôme

```
ModuleNotFoundError: No module named 'psycopg2'
```

Le job `superset-init-db` échoue en `Error` immédiatement après le démarrage.

### Cause

L'image officielle `apache/superset:5.0.0` n'inclut pas le driver Python `psycopg2` pour PostgreSQL. Superset ne peut donc pas se connecter à la base de données.

### Solution

Installer `psycopg2-binary` via le `bootstrapScript` dans le `values.yaml`, en ciblant le répertoire `site-packages` du venv Superset :

```yaml
bootstrapScript: |
  #!/bin/bash
  if [ ! -f ~/bootstrap ]; then echo "Running Superset with uid {{ .Values.runAsUser }}" > ~/bootstrap; fi
  pip3 install --quiet --target /app/.venv/lib/python3.10/site-packages psycopg2-binary
```

> **Pourquoi `--target` ?** Le venv `/app/.venv` n'inclut pas `pip`, et le `pip` système installe dans le Python système, pas dans le venv utilisé par Superset. L'option `--target` permet d'installer directement dans le bon répertoire.

---

## Problème 4 : Namespace bloqué en `Terminating`

### Symptôme

```
superset   Terminating   2m51s
```

Le namespace reste bloqué indéfiniment à la suppression.

### Cause

Des finalizers Kubernetes empêchent la suppression complète du namespace.

### Solution

Forcer la suppression en retirant les finalizers via l'API :

```bash
kubectl get namespace superset -o json \
  | sed 's/"kubernetes"//' \
  | kubectl replace --raw "/api/v1/namespaces/superset/finalize" -f -
```

---

## Problème 5 : Port 8088 déjà utilisé pour le port-forward

### Symptôme

```
Unable to listen on port 8088: unable to create listener: 
Error listen tcp4 0.0.0.0:8088: bind: address already in use
```

### Cause

Un autre processus (probablement Superset lui-même via un déploiement précédent) écoute déjà sur le port 8088 de la machine hôte.

### Solution

Utiliser un port alternatif pour le port-forward :

```bash
kubectl port-forward -n superset svc/superset 8080:8088 --address 0.0.0.0
```

Superset est alors accessible sur **http://\<IP_PUBLIQUE\>:8080**.

---

## Vérifications générales utiles

```bash
# Statut de tous les pods
kubectl get pods -n superset

# Logs d'un pod spécifique
kubectl logs <pod-name> -n superset

# Détail des events d'un pod (utile pour ErrImagePull)
kubectl describe pod <pod-name> -n superset | grep -A15 "Events:"

# Vérifier la connectivité PostgreSQL depuis le cluster
kubectl run test-pg --image=busybox --rm -it --restart=Never -- nc -zv <DB_HOST> 5432

# Vérifier l'espace disque
df -h

# Vérifier les images chargées dans un noeud KIND
docker exec superset-cluster-worker ctr --namespace=k8s.io images list
```
