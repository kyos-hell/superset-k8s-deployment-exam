#!/bin/bash
# ============================================================
# Test du HPA (HorizontalPodAutoscaler) Superset
# Lance N pods en parallèle, chacun avec K boucles concurrentes,
# pour dépasser le seuil CPU/RAM et déclencher le scale-out.
# ============================================================

set -euo pipefail

NAMESPACE="superset"
HPA_NAME="superset-hpa"
LOAD_POD_PREFIX="hpa-load"   # pods nommés hpa-load-0 … hpa-load-N
SUPERSET_SVC="superset"
SUPERSET_PORT="8088"
WATCH_INTERVAL=5    # secondes entre chaque affichage
LOAD_DURATION=180   # secondes de charge (3 min)
LOAD_WORKERS=8      # nombre de pods de charge en parallèle
THREADS_PER_POD=15  # boucles wget concurrentes par pod
# Total : LOAD_WORKERS × THREADS_PER_POD = 120 requêtes simultanées

print_step()  { echo -e "\n\033[1;34m[STEP]\033[0m $*"; }
print_ok()    { echo -e "\033[1;32m[OK]\033[0m $*"; }
print_info()  { echo -e "\033[1;33m[INFO]\033[0m $*"; }
print_error() { echo -e "\033[1;31m[ERROR]\033[0m $*"; }

cleanup() {
  print_step "Nettoyage : suppression des pods de charge..."
  for i in $(seq 0 $(( LOAD_WORKERS - 1 ))); do
    kubectl delete pod "${LOAD_POD_PREFIX}-${i}" -n "$NAMESPACE" \
      --ignore-not-found --grace-period=0 2>/dev/null || true
  done
  print_ok "Pods de charge supprimés."
}
trap cleanup EXIT

# ─── 1. Pré-requis ────────────────────────────────────────────
print_step "Vérification des pré-requis..."

if ! kubectl get hpa "$HPA_NAME" -n "$NAMESPACE" &>/dev/null; then
  print_error "HPA '$HPA_NAME' introuvable dans namespace '$NAMESPACE'."
  print_info  "Vérifiez que le déploiement Helm est bien en place et que"
  print_info  "supersetNode.autoscaling.enabled=true dans values.yaml."
  exit 1
fi

if ! kubectl get deployment metrics-server -n kube-system &>/dev/null; then
  print_error "metrics-server introuvable dans kube-system."
  print_info  "Installez-le :"
  print_info  "  kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml"
  print_info  "  kubectl patch deployment metrics-server -n kube-system \\"
  print_info  "    --type='json' -p='[{\"op\":\"add\",\"path\":\"/spec/template/spec/containers/0/args/-\",\"value\":\"--kubelet-insecure-tls\"}]'"
  exit 1
fi

print_ok "HPA et metrics-server présents."

# ─── 2. État initial ─────────────────────────────────────────
print_step "État initial du HPA :"
kubectl get hpa "$HPA_NAME" -n "$NAMESPACE"
echo ""
print_step "Pods actuels :"
kubectl get pods -n "$NAMESPACE" -l "app=superset" --no-headers | grep -v "worker\|beat\|flower" || \
kubectl get pods -n "$NAMESPACE" --no-headers

# ─── 3. Lancer les générateurs de charge ─────────────────────
print_step "Lancement de $LOAD_WORKERS pods × $THREADS_PER_POD threads ($LOAD_DURATION s)..."
print_info "Endpoints ciblés : /login/ (lourd) + /health (léger, en alternance)"
BASE_URL="http://${SUPERSET_SVC}.${NAMESPACE}.svc.cluster.local:${SUPERSET_PORT}"

# Boucle de charge par pod : K threads en arrière-plan qui alternent
# entre /login/ (rendu Python/Jinja lourd) et /api/v1/security/csrf_token/
LOAD_CMD="for t in \$(seq 1 ${THREADS_PER_POD}); do
  (while true; do
    wget -q -O /dev/null --timeout=3 ${BASE_URL}/login/ 2>/dev/null
    wget -q -O /dev/null --timeout=3 ${BASE_URL}/health  2>/dev/null
  done) &
done
wait"

for i in $(seq 0 $(( LOAD_WORKERS - 1 ))); do
  kubectl run "${LOAD_POD_PREFIX}-${i}" \
    --image=busybox:1.36 \
    --restart=Never \
    --namespace="$NAMESPACE" \
    --command -- /bin/sh -c "$LOAD_CMD" 2>/dev/null &
done
wait   # attendre que tous les kubectl run soient soumis

print_ok "$LOAD_WORKERS pods de charge lancés ($(( LOAD_WORKERS * THREADS_PER_POD )) requêtes simultanées)."

# ─── 4. Surveiller le scale-out ──────────────────────────────
print_step "Surveillance du HPA pendant $LOAD_DURATION secondes..."
print_info "(Le HPA peut mettre ~60-90 s à réagir par défaut)"

MAX=$(kubectl get hpa "$HPA_NAME" -n "$NAMESPACE" -o jsonpath='{.spec.maxReplicas}')
END_TIME=$(( $(date +%s) + LOAD_DURATION ))
while [ "$(date +%s)" -lt "$END_TIME" ]; do
  echo -e "\n--- $(date '+%H:%M:%S') ---"
  kubectl get hpa "$HPA_NAME" -n "$NAMESPACE" \
    --no-headers \
    -o custom-columns="NAME:.metadata.name,REFERENCE:.spec.scaleTargetRef.name,TARGETS:.status.currentMetrics[*].resource.current.averageUtilization,MIN:.spec.minReplicas,MAX:.spec.maxReplicas,REPLICAS:.status.currentReplicas"
  kubectl get pods -n "$NAMESPACE" --no-headers | grep -v "worker\|beat\|flower\|${LOAD_POD_PREFIX}" | \
    awk '{print $1, $2, $3}' || true
  CURRENT=$(kubectl get hpa "$HPA_NAME" -n "$NAMESPACE" -o jsonpath='{.status.currentReplicas}')
  if [ "${CURRENT}" -ge "${MAX}" ]; then
    print_ok "Scale-out complet : $CURRENT/$MAX replicas atteints ✅ — arrêt de la charge."
    break
  fi
  sleep "$WATCH_INTERVAL"
done

# ─── 5. Stopper la charge et observer le scale-in ─────────────
print_step "Arrêt de la charge — observation du scale-in (jusqu'à 5 min)..."
# Supprimer tous les pods de charge immédiatement
for i in $(seq 0 $(( LOAD_WORKERS - 1 ))); do
  kubectl delete pod "${LOAD_POD_PREFIX}-${i}" -n "$NAMESPACE" \
    --ignore-not-found --grace-period=0 2>/dev/null || true
done
trap - EXIT   # désactiver le trap, on a déjà nettoyé

SCALEDOWN_WAIT=300
END_TIME=$(( $(date +%s) + SCALEDOWN_WAIT ))
while [ "$(date +%s)" -lt "$END_TIME" ]; do
  echo -e "\n--- $(date '+%H:%M:%S') ---"
  kubectl get hpa "$HPA_NAME" -n "$NAMESPACE" \
    --no-headers \
    -o custom-columns="NAME:.metadata.name,REFERENCE:.spec.scaleTargetRef.name,MIN:.spec.minReplicas,MAX:.spec.maxReplicas,REPLICAS:.status.currentReplicas"
  CURRENT=$(kubectl get hpa "$HPA_NAME" -n "$NAMESPACE" -o jsonpath='{.status.currentReplicas}')
  MIN=$(kubectl get hpa "$HPA_NAME" -n "$NAMESPACE" -o jsonpath='{.spec.minReplicas}')
  if [ "$CURRENT" -le "$MIN" ]; then
    print_ok "Scale-in terminé : replicas = $CURRENT (minReplicas = $MIN)"
    break
  fi
  sleep "$WATCH_INTERVAL"
done

# ─── 6. Résultat final ────────────────────────────────────────
print_step "État final du HPA :"
kubectl get hpa "$HPA_NAME" -n "$NAMESPACE"
echo ""
print_ok "Test HPA terminé ✅"
