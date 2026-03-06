# Phase 1: Setup Initial & Installation des Dépendances

## Objectif
- Diagnostic de l'environnement
- Installation de Docker, kubectl, et Kind
- Préparation du système pour les étapes suivantes

## 1. Diagnostic du système

### Vérifier l'OS
```bash
uname -a
cat /etc/os-release
```

**Requis:**
- Linux (Ubuntu 20.04+, Debian 11+, CentOS 8+ ou compatible)

### Vérifier les ressources
```bash
# CPU
nproc
cat /proc/cpuinfo | grep processor | wc -l

# RAM
free -h

# Disque
df -h /

# Swap
free -h | grep Swap
```

**Recommandé:**
- CPU: 4+ cores
- RAM: 16GB minimum
- Disque: 50GB minimum
- Swap: 4GB+

## 2. Installation des dépendances

### 2.1 Mises à jour système
```bash
sudo apt update
sudo apt upgrade -y
```

### 2.2 Installer Docker ✅

```bash
# Installer Docker officiellement (script get.docker.com)
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh

# Vérification
docker --version  # Docker 29.3.0 ✅
docker ps         # Pas d'erreur = OK
```

**Résultat attendu:**
```
Docker version 29.3.0 or newer
Daemon running and accessible
```

### 2.3 Installer kubectl ✅

```bash
# Télécharger la dernière version stable
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x kubectl
sudo mv kubectl /usr/local/bin/

# Vérifier
kubectl version --client  # v1.35.2 or newer ✅
```

### 2.4 Installer Kind ✅

```bash
# Télécharger Kind
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.20.0/kind-linux-amd64
chmod +x ./kind
sudo mv ./kind /usr/local/bin/

# Vérifier
kind version  # v0.20.0 ✅
```

### 2.5 Installer Helm ✅

```bash
# Paquet Helm via script officiel
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# Vérifier
helm version  # v3.20.0 or newer ✅
```

### 2.6 Outils additionnels ✅

```bash
# Installer tous les outils utiles
sudo apt install -y postgresql-client curl git jq wget nano

# Vérifications
psql --version  # PostgreSQL client ✅
git --version   # Git CLI ✅
```

## **✅ Phase 1 Complétée!**

| Composant | Version | Statut |
|-----------|---------|--------|
| Docker | 29.3.0 | ✅ |
| kubectl | v1.35.2 | ✅ |
| Kind | v0.20.0 | ✅ |
| Helm | v3.20.0 | ✅ |
| PostgreSQL client | Latest | ✅ |
| Git | Latest | ✅ |

## 3. Script d'automatisation

Un script `01-install-dependencies.sh` est fourni pour automatiser cette phase:

```bash
chmod +x scripts/01-install-dependencies.sh
./scripts/01-install-dependencies.sh
```

Ce script:
- ✅ Vérifie les dépendances existantes
- ✅ Installe Docker s'il est absent
- ✅ Installe kubectl
- ✅ Installe Kind
- ✅ Valide les installations

## 4. Validation

Après l'installation, vérifier que tout fonctionne:

```bash
# Docker
docker --version
docker ps

# Kubernetes
kubectl version --client
kubectl cluster-info || echo "Pas de cluster créé (normal)"

# Kind
kind version

# Vérifier les permissions
docker ps
```

**Tous les outils doivent être présents et fonctionnels.**

## 5. Configuration de base

### 5.1 Configurer Docker pour Kind

`~/.docker/daemon.json`:
```json
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  },
  "storage-driver": "overlay2"
}
```

Redémarrer Docker:
```bash
sudo systemctl restart docker
```

### 5.2 Préparer les répertoires

```bash
# Créer les répertoires pour données persistantes
mkdir -p data/postgres
mkdir -p data/redis
mkdir -p backups
```

## 6. Prochaines étapes

✅ Une fois cette phase complétée, passez à: **[02-POSTGRES.md](02-POSTGRES.md)**

---

**Vérification finale:**
```bash
echo "=== System Check ==="
echo "Docker: $(docker --version)"
echo "kubectl: $(kubectl version --client --short)"
echo "Kind: $(kind version)"
echo "RAM: $(free -h | grep Mem | awk '{print $2}')"
echo "Disque: $(df -h / | awk 'NR==2 {print $4} " libre"')"
```
