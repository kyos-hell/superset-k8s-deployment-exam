# Phase 4: Apache Superset Deployment

## ⭐ Lisez ceci: [04-SUPERSET-HELM.md](04-SUPERSET-HELM.md)

Nous utilisons **Helm Chart officiel Apache Superset** pour le déploiement.

### Avantages de cette approche:

✅ **Chart officiel** maintenu par Apache  
✅ **Installation simplifiée** - pas besoin d'écrire les manifests  
✅ **Mises à jour faciles** - `helm upgrade`  
✅ **Rollback** - retour arrière si problème  
✅ **Meilleure pratique** - idéal pour production  

### Configuration:

- **Values file**: `helm/superset-values.yaml`
- **PostgreSQL**: Standalone externe (hôte machine)
- **Redis**: Déployé via Helm (cache)
- **Superset**: 2 replicas (haute disponibilité)

### Étapes rapides:

```bash
# 1. Ajouter le repo Superset
helm repo add superset https://apache.github.io/superset
helm repo update

# 2. Créer le secret
kubectl create secret generic superset-secret \
  -n superset \
  --from-literal=postgresql-password='PASSWORD' \
  --from-literal=secret-key='SECRET_KEY'

# 3. Installer Superset
helm install superset superset/superset \
  -n superset \
  -f helm/superset-values.yaml

# 4. Accéder
# http://51.15.252.131:8088
# Username: admin / Password: voir superset-values.yaml
```

---

📖 **Documentation complète**: [04-SUPERSET-HELM.md](04-SUPERSET-HELM.md)

