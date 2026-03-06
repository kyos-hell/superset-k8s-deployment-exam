# Phase 2: PostgreSQL Installation & Configuration

## Objectif
- Installer PostgreSQL directement sur la machine (pas de Docker/K8s)
- Configurer la base de données de métadonnées pour Superset
- Créer des données de démonstration

## 1. Installation PostgreSQL

### 1.1 Installer PostgreSQL depuis les packages

```bash
# Mettre à jour les packages
sudo apt update
sudo apt upgrade -y

# Installer PostgreSQL
sudo apt install -y postgresql postgresql-contrib postgresql-client

# Vérifier la version
psql --version
```

### 1.2 Vérifier le service

```bash
# Status du service
sudo systemctl status postgresql

# Activer au démarrage
sudo systemctl enable postgresql

# Démarrer/Redémarrer si needed
sudo systemctl restart postgresql
```

### 1.3 Vérifier la connexion

```bash
# Se connecter en tant que postgresql
sudo -u postgres psql

# Dans psql:
\l              # Lister les bases
\du             # Lister les utilisateurs  
\q              # Quitter
```

## 2. Configuration PostgreSQL

### 2.1 Créer la base de données Superset

```bash
# Se connecter à PostgreSQL
sudo -u postgres psql

# Dans psql:
CREATE DATABASE superset_db
    WITH ENCODING 'UTF8'
    LOCALE 'en_US.UTF-8'
    TEMPLATE template0;
```

### 2.2 Créer l'utilisateur PostgreSQL

```bash
# Dans psql (suite):
CREATE USER superset_user WITH PASSWORD '<DB_PASSWORD>';

-- Donner les permissions
ALTER ROLE superset_user SET search_path = public;

-- Donner tous les droits sur la base
GRANT ALL PRIVILEGES ON DATABASE superset_db TO superset_user;

-- Permissions sur le schéma
\c superset_db
GRANT ALL ON SCHEMA public TO superset_user;
GRANT ALL ON ALL TABLES IN SCHEMA public TO superset_user;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO superset_user;

\q  # Quitter
```

**⚠️ IMPORTANT:** Remplacez `CHANGE_THIS_PASSWORD` par un mot de passe sécurisé!

### 2.3 Vérifier la connexion

```bash
# Test de connexion depuis la machine locale
psql -h localhost -U superset_user -d superset_db

# Dans psql:
SELECT version();
\q
```

### 2.4 Configurer l'accès réseau (optionnel)

Si vous avez besoin d'accéder à PostgreSQL depuis Kubernetes:

**Éditer `/etc/postgresql/16/main/postgresql.conf`:**
```bash
sudo nano /etc/postgresql/16/main/postgresql.conf
```

Trouver et modifier:
```
listen_addresses = '*'  # Écouter sur toutes les interfaces
```

**Éditer `/etc/postgresql/16/main/pg_hba.conf`:**
```bash
sudo nano /etc/postgresql/16/main/pg_hba.conf
```

Ajouter (pour Docker/K8s):
```
# TYPE  DATABASE        USER            ADDRESS                 METHOD
host    superset_db     superset_user   0.0.0.0/0               md5
```

Redémarrer PostgreSQL:
```bash
sudo systemctl restart postgresql
```

## 3. Créer les données de démonstration

## 3. Données de démonstration

La table `sales_demo` a été créée dans `superset_db` pour alimenter le dashboard Superset.
Voir **[06-DASHBOARD-DEMO.md](06-DASHBOARD-DEMO.md)** pour le détail complet.

```bash
# Vérifier que la table existe et contient les données
PGPASSWORD='<DB_PASSWORD>' psql -h localhost -U superset_user -d superset_db \
  -c "SELECT * FROM sales_demo;"
```

**Résultat attendu** : 7 lignes (Laptop, Smartphone, Chaise, Bureau, Tablette, Lampe, Casque)

```sql
-- Vérifier que superset_user peut accéder
\q
```

```bash
psql -h localhost -U superset_user -d superset_db -c "SELECT * FROM demo_sales LIMIT 3;"
```

## 4. Configuration sécurisée

### 4.1 Sauvegarde des credentials

Créer un fichier `postgres/.pgpass` sur votre machine locale:
```
localhost:5432:superset_db:superset_user:YOUR_PASSWORD
```

Permissions:
```bash
chmod 600 postgres/.pgpass
```

### 4.2 Politique d'accès

Minimum recommandé:
- ✅ PostgreSQL sur machine locale uniquement
- ✅ Firewall allow K8s → PostgreSQL
- ✅ Superset_user readonly sauf sur superset_db
- ✅ Mots de passe forts (12+ caractères)

## 5. Validation

```bash
# Vérifier le service
sudo systemctl status postgresql

# Vérifier la connexion
PGPASSWORD='<DB_PASSWORD>' psql -h localhost -U superset_user -d superset_db -c "SELECT version();"

# Vérifier les tables
PGPASSWORD='<DB_PASSWORD>' psql -h localhost -U superset_user -d superset_db -c "\dt"

# Résultats obtenus ✅
# PostgreSQL 16.13 (Ubuntu 16.13-0ubuntu0.24.04.1)
# Tables: sales_demo (7 lignes)
```

✅ PostgreSQL est prêt!

**Passez à**: **[03-KUBERNETES.md](03-KUBERNETES.md)**

---

## Troubleshooting

### "psql: FATAL:  Peer authentication failed"
```bash
# Utiliser sudo
sudo -u postgres psql
```

### "cannot connect to server: No such file or directory"
```bash
# PostgreSQL n'est pas démarré
sudo systemctl start postgresql
```

### Réinitialiser un utilisateur
```bash
sudo -u postgres psql
DROP DATABASE superset_db;
DROP USER superset_user;
# Puis recommencer la création
```
