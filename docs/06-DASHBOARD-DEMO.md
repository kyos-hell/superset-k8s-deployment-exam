# Phase 5: Dashboard de Démonstration

**Status**: ✅ Complété  
**Date**: Mars 2026  
**Dépendances**: Phase 2 ✅ (PostgreSQL), Phase 4 ✅ (Superset déployé)

---

## Objectif

Créer un jeu de données de démonstration dans PostgreSQL et construire un tableau de bord interactif dans Apache Superset, conformément aux exigences du test technique.

---

## Étape 1 : Vérification de la connexion PostgreSQL depuis les pods

Avant de créer le jeu de données, nous avons validé que Superset peut bien atteindre PostgreSQL sur la machine hôte.

```bash
# Vérifier les variables de connexion injectées dans le pod
kubectl exec -n superset \
  $(kubectl get pod -n superset -l app=superset -o jsonpath='{.items[0].metadata.name}') \
  -- bash -c "env | grep DB_"
```

**Résultat obtenu** :
```
DB_HOST=51.15.252.131
DB_PORT=5432
DB_USER=superset_user
DB_NAME=superset_db
DB_PASS=<DB_PASSWORD>
```

Validation TCP/Python depuis le pod :
```bash
kubectl exec -n superset \
  $(kubectl get pod -n superset -l app=superset -o jsonpath='{.items[0].metadata.name}') \
  -- bash -c 'python -c "import psycopg2; conn = psycopg2.connect(host=\"51.15.252.131\", port=5432, dbname=\"superset_db\", user=\"superset_user\", password=\"<DB_PASSWORD>\"); print(\"CONNEXION OK:\", conn.server_version); conn.close()"'
```

**Résultat** : `CONNEXION OK: 160013` → PostgreSQL **16.13** ✅

---

## Étape 2 : Création du jeu de données de démonstration

La table `sales_demo` simule des ventes par produit, catégorie et région géographique.

```bash
PGPASSWORD='<DB_PASSWORD>' psql -h 51.15.252.131 -U superset_user -d superset_db -c "
CREATE TABLE IF NOT EXISTS sales_demo (
  id       SERIAL PRIMARY KEY,
  date     DATE          NOT NULL,
  product  VARCHAR(50),
  category VARCHAR(30),
  revenue  NUMERIC(10,2),
  quantity INT,
  region   VARCHAR(30)
);

INSERT INTO sales_demo (date, product, category, revenue, quantity, region) VALUES
  ('2026-01-01', 'Laptop',      'Electronics', 1200.00,  3, 'Europe'),
  ('2026-01-15', 'Smartphone',  'Electronics',  800.00,  5, 'Amerique'),
  ('2026-02-01', 'Chaise',      'Mobilier',     250.00, 10, 'Europe'),
  ('2026-02-10', 'Bureau',      'Mobilier',     450.00,  4, 'Asie'),
  ('2026-03-01', 'Tablette',    'Electronics',  600.00,  7, 'Amerique'),
  ('2026-03-05', 'Lampe',       'Mobilier',      80.00, 15, 'Europe'),
  ('2026-03-06', 'Casque',      'Electronics',  150.00, 12, 'Asie');

SELECT COUNT(*) AS lignes_inserees FROM sales_demo;
"
```

**Résultat** :
```
CREATE TABLE
INSERT 0 7
 lignes_inserees
-----------------
               7
```

### Structure de la table

| Colonne    | Type           | Description                        |
|------------|----------------|------------------------------------|
| `id`       | SERIAL PK      | Identifiant unique auto-incrémenté |
| `date`     | DATE           | Date de la vente                   |
| `product`  | VARCHAR(50)    | Nom du produit                     |
| `category` | VARCHAR(30)    | Catégorie (`Electronics`, `Mobilier`) |
| `revenue`  | NUMERIC(10,2)  | Chiffre d'affaires en euros        |
| `quantity` | INT            | Quantité vendue                    |
| `region`   | VARCHAR(30)    | Région de vente                    |

---

## Étape 3 : Connexion de la base dans l'UI Superset

1. Accéder à Superset : http://51.15.252.131:8088 (`admin` / `<ADMIN_PASSWORD>`)
2. **Settings → Database Connections → + Database**
3. Sélectionner **PostgreSQL**
4. Remplir les paramètres :

| Champ           | Valeur             |
|-----------------|--------------------|
| Display Name    | `Demo PostgreSQL`  |
| Host            | `51.15.252.131`    |
| Port            | `5432`             |
| Database name   | `superset_db`      |
| Username        | `superset_user`    |
| Password        | `<DB_PASSWORD>`    |

5. Cliquer **Test Connection** → `Connection looks good!` ✅
6. Cliquer **Connect**

---

## Étape 4 : Création du Dataset

1. Menu **Datasets → + Dataset**
2. Remplir :
   - **Database** : `Demo PostgreSQL`
   - **Schema** : `public`
   - **Table** : `sales_demo`
3. Cliquer **Create Dataset and Create Chart**

---

## Étape 5 : Création des Charts

### Chart 1 — Revenue par Catégorie (Bar Chart)

| Paramètre  | Valeur                   |
|------------|--------------------------|
| Type       | Bar Chart                |
| X-Axis     | `category`               |
| Metrics    | `SUM(revenue)`           |
| Titre      | `Revenue par Catégorie`  |

**Sauvegarde** : Créer le nouveau dashboard `Demo Sales Dashboard` lors du premier save.

---

### Chart 2 — Revenue par Région (Pie Chart)

| Paramètre  | Valeur                |
|------------|-----------------------|
| Type       | Pie Chart             |
| Dimensions | `region`              |
| Metrics    | `SUM(revenue)`        |
| Titre      | `Revenue par Region`  |

**Sauvegarde** : Ajouter au dashboard existant `Demo Sales Dashboard`.

---

### Chart 3 — Quantité vendue par Produit (Bar Chart)

| Paramètre  | Valeur                        |
|------------|-------------------------------|
| Type       | Bar Chart                     |
| X-Axis     | `product`                     |
| Metrics    | `SUM(quantity)`               |
| Titre      | `Quantite vendue par Produit` |

**Sauvegarde** : Ajouter au dashboard existant `Demo Sales Dashboard`.

---

### Chart 4 — Revenue par Région et Catégorie (Grouped Bar Chart)

Ce chart croise deux dimensions pour montrer la répartition du chiffre d'affaires par zone géographique et par type de produit.

| Paramètre   | Valeur                              |
|-------------|-------------------------------------|
| Type        | Bar Chart                           |
| X-Axis      | `region`                            |
| Metrics     | `SUM(revenue)`                      |
| Dimensions  | `category`                          |
| Titre       | `Revenue par Region et Categorie`   |

**Sauvegarde** : Ajouter au dashboard existant `Demo Sales Dashboard`.

---

### Chart 5 — Classement des Produits (Table)

Vue tabulaire complète triée par chiffre d'affaires décroissant, permettant une lecture rapide de tous les indicateurs par produit.

| Paramètre  | Valeur                                                              |
|------------|---------------------------------------------------------------------|
| Type       | Table                                                               |
| Columns    | `product`, `category`, `region`, `SUM(quantity)`, `SUM(revenue)`   |
| Sort by    | `SUM(revenue)` décroissant                                          |
| Titre      | `Classement des Produits`                                           |

**Sauvegarde** : Ajouter au dashboard existant `Demo Sales Dashboard`.

---

## Résultat final

Le dashboard **Demo Sales Dashboard** est accessible via :

**http://51.15.252.131:8088/dashboard/list**

Il contient 5 visualisations complémentaires :

| # | Chart | Type | Indicateur |
|---|-------|------|------------|
| 1 | Revenue par Catégorie | Bar Chart | `SUM(revenue)` par `category` |
| 2 | Revenue par Région | Pie Chart | `SUM(revenue)` par `region` |
| 3 | Quantité vendue par Produit | Bar Chart | `SUM(quantity)` par `product` |
| 4 | Revenue par Région et Catégorie | Grouped Bar Chart | `SUM(revenue)` par `region` + `category` |
| 5 | Classement des Produits | Table | Tous indicateurs triés par revenue |

Le jeu de données source `sales_demo` est stocké dans PostgreSQL sur la machine hôte, conformément aux exigences du test technique (PostgreSQL hors Docker/Kubernetes).
