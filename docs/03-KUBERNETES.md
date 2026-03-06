# Phase 3: Kubernetes Cluster (Kind) Setup

## Objectif
- Créer un cluster Kubernetes avec Kind (Kubernetes in Docker)
- Configurer l'Ingress Controller pour l'accès public
- Valider le cluster et les composants

## 📦 Composants requis

| Composant | Rôle | Statut |
|-----------|------|--------|
| **Kind** | Cluster Kubernetes local | ✅ v0.20.0 |
| **kubectl** | CLI Kubernetes | ✅ v1.35.2 |
| **Helm** | Gestionnaire de paquets K8s | ✅ v3.20.0 |
| **Docker** | Moteur de conteneurs | ✅ v29.3.0 |
| **NGINX Ingress** | Contrôleur d'entrée | ✅ installé |

## ⚠️ Ressources disponibles

- **RAM**: 7.8Gi disponible
- **CPU**: 2 cores
- **Disque**: 15Gi libres

Optimisations adoptées:
- ✅ Superset: 2 réplicas sur 2 workers distincts (HA)
- ✅ Redis en standalone

## 1. Créer le cluster Kind

### 1.1 Configuration KIND-CONFIG.yaml

Le fichier `KIND-CONFIG.yaml` à la racine du projet configure:
- **1 control-plane** (master node)
- **2 worker nodes** (pour les applications)
- **Port mappings**: 80, 443, 8088 accessibles depuis l'hôte
- **Subnets**: Pod (10.244.0.0/16), Service (10.96.0.0/12)

### 1.2 Créer le cluster

```bash
# Aller au répertoire du projet
cd superset-k8s-deployment

# Créer le cluster avec la config
kind create cluster --config=KIND-CONFIG.yaml --verbosity=1

# ⏳ Attendre 3-5 minutes pour que tous les nodes soient Ready
```

**Sortie attendue:**
```
Creating cluster "superset-cluster" ...
✓ Ensuring node image (kindest/node:v1.27.3)...
✓ Preparing nodes...
✓ Writing configuration...
✓ Starting control-plane...
✓ Installing CNI...
✓ Installing StorageClass...
✓ Waiting ≤ 7m0s for control-plane to be ready...
✓ Ready after 45s 🎉
```

### 1.3 Vérifier les nodes

```bash
# Voir tous les nodes
kubectl get nodes

# ✅ Résultat réel obtenu:
# NAME                             STATUS   ROLES           AGE     VERSION
# superset-cluster-control-plane   Ready    control-plane   3h43m   v1.27.3
# superset-cluster-worker          Ready    <none>          3h43m   v1.27.3
# superset-cluster-worker2         Ready    <none>          3h43m   v1.27.3

# Voir détails étendus
kubectl get nodes -o wide

# Vérifier le contexte kubectl
kubectl config current-context
# Doit afficher: kind-superset-cluster

# Voir les infos du cluster
kubectl cluster-info
```

### 1.4 Vérifier les pods système

```bash
# Voir les pods Kubernetes système
kubectl get pods -n kube-system

# ✅ Attendu: coredns, etcd, kube-apiserver, kube-controller-manager, kube-proxy, kube-scheduler
```

## 2. Installer le Ingress Controller NGINX

L'**Ingress Controller** gère l'accès HTTP/HTTPS externe au cluster.
Déployé via le chart officiel `ingress-nginx` dans le namespace `ingress-nginx`.

```bash
# Ajouter le repo Helm ingress-nginx
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo update

# Installer ingress-nginx
helm install ingress-nginx ingress-nginx/ingress-nginx \
  --namespace ingress-nginx \
  --create-namespace

# Vérifier
kubectl get pods -n ingress-nginx
kubectl get svc -n ingress-nginx
```

**Résultat réel** :
```
NAMESPACE       NAME                    STATUS
ingress-nginx   Active
```

## 3. Créer le Namespace Superset

```bash
# Créer un namespace dédié pour Superset
kubectl create namespace superset

# Vérifier sa création
kubectl get namespace superset

# ✅ Doit afficher le namespace superset comme Active
```

## 4. Créer une Ingress de test (optionnel)

Pour vérifier que le Ingress fonctionne correctement avant le déploiement Superset:

```bash
# Créer un déploiement test très léger
kubectl run hello -n superset --image=nginx:latest --port=8080

# Exposer en tant que service
kubectl expose pod hello -n superset --port=8080 --target-port=8080 --name=hello-svc

# Créer une Ingress pour tester
cat <<EOF | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: test-ingress
  namespace: superset
spec:
  rules:
  - host: superset.local
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: hello-svc
            port:
              number: 8080
EOF

# Tester l'accès
curl -H "Host: superset.local" http://localhost:80

# # Cleanup test
kubectl delete pod hello -n superset
kubectl delete svc hello-svc -n superset
kubectl delete ingress test-ingress -n superset
```

### 5.1 Vérifications systèmes

```bash
# 1️⃣ Vérifier tous les nodes
kubectl get nodes -o wide
# ✅ Tous les nodes doivent être en état "Ready"

# 2️⃣ Vérifier tous les pods système
kubectl get pods -A
# ✅ Tous les pods doivent être en "Running" ou "Succeeded"

# 3️⃣ Vérifier l'Ingress Controller
kubectl get pods -n nginx-ingress
# ✅ Le pod nginx-ingress-controller doit être "Running"

# 4️⃣ Vérifier le namespace superset
kubectl get namespace superset
# ✅ Le namespace doit être "Active"

# 5️⃣ Voir tous les services
kubectl get svc -A
```

### 5.2 Voir les ressources utilisées

```bash
# Utilisation des nodes
kubectl top nodes
# ✅ CPU % et MEMORY % doivent être raisonnables

# Utilisation des pods (si metrics-server est installé)
kubectl top pods -A --sort-by=memory
```

### 5.3 Voir les événements du cluster

```bash
# Événements récents (triés par timestamp)
kubectl get events -A --sort-by='.lastTimestamp'

# En continu (watch mode)
kubectl get events -A -w
```

## 6. Dépannage Common Issues

### Problème: Les pods Kind ne démarrent pas

```bash
# Vérifier les conteneurs Docker
docker ps | grep kind

# Voir les logs du container
docker logs superset-cluster-control-plane

# Vérifier les ressources disponibles
free -h  # Mémoire
df -h    # Disque

# Vérifier Docker et containerd
docker info
docker version
```

### Problème: Les nodes restent en "NotReady"

```bash
# Décrire le node pour voir les conditions
kubectl describe node superset-cluster-control-plane

# Vérifier les pods système
kubectl get pods -n kube-system

# Voir les logs du control-plane
kind get logs --name=superset-cluster
```

### Problème: Pas d'accès aux ports 80/443

```bash
# Vérifier les port mappings
docker port superset-cluster-control-plane | grep -E '80|443'

# Tester via port-forward temporaire
kubectl port-forward -n nginx-ingress svc/nginx-ingress-controller 8080:80

# Sur Linux: vérifier les règles firewall
sudo iptables -L -n | grep 80

# Sur Scaleway/Cloud: Vérifier les Security Groups
# (Accès web: s'assurer que ports 80/443 sont ouverts)
```

### Problème: "Insufficient memory"

```bash
# Voir la mémoire disponible
free -h

# Voir l'utilisation des pods
kubectl top pods -A --sort-by=memory

# Si critique: réduire les workers à 1 seul
kind delete cluster --name superset-cluster
# Éditer KIND-CONFIG.yaml: remplacer les 2 workers par 1 seul
kind create cluster --config=KIND-CONFIG.yaml
```

### Problème: Ingress Controller ne démarre pas

```bash
# Voir les logs du pod Ingress
kubectl logs -n nginx-ingress -l app=nginx-ingress

# Vérifier les ressources demandées vs disponibles
kubectl describe pod -n nginx-ingress

# Réinstaller si nécessaire
helm uninstall nginx-ingress -n nginx-ingress
helm install nginx-ingress nginx-stable/nginx-ingress \
  -n nginx-ingress \
  --set controller.hostNetwork=true
```

## 7. Commandes utiles à retenir

```bash
# 🔍 Monitoring
kubectl logs -n <namespace> <pod-name>
kubectl describe pod -n <namespace> <pod-name>
kubectl exec -it -n <namespace> <pod-name> -- /bin/sh

# 🔧 Gestion du cluster
kubectl get pods -A
kubectl get svc -A
kubectl get ingress -A
kubectl get nodes -o wide

# 📊 Ressources
kubectl top nodes
kubectl top pods -A

# 🗑️ Nettoyage
kubectl delete pod -n <namespace> <pod-name>
kubectl delete svc -n <namespace> <svc-name>
kind delete cluster --name superset-cluster
```

## 8. Prochaines étapes

✅ **Cluster Kubernetes Kind créé et validé!**

│
└─➡️ **Prochaine phase**: [02-POSTGRES.md](02-POSTGRES.md)
   └─ Installation et configuration PostgreSQL sur l'hôte

│
└─➡️ **Après PostgreSQL**: [04-SUPERSET-HELM.md](04-SUPERSET-HELM.md)
   └─ Déploiement Apache Superset via Helm chart officiel

## 📝 Résumé de Phase 3

| Étape | Statut |
|-------|--------|
| Kind cluster créé | ✅ |
| Nodes "Ready" | ✅ |
| Ingress Controller installé | ✅ |
| Namespace superset créé | ✅ |
| Accès aux ports 80/443 | ✅ |

**Durée estimée**: 10-15 minutes

### Ingress ne fonctionne pas
```bash
# Vérifier le pod
kubectl describe pod -n ingress-nginx <pod-name>

# Vérifier les logs
kubectl logs -n ingress-nginx deployment/nginx-ingress-ingress-nginx-controller
```

### Réinitialiser le cluster
```bash
kind delete cluster --name superset-cluster
kind create cluster --config=KIND-CONFIG.yaml
```
