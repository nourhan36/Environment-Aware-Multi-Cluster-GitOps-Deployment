#!/usr/bin/env bash

# Script: register-clusters.sh
# Description: Register development and production workload clusters in Argo CD with environment labels.

set -euo pipefail

DEV_CONTEXT="${1:-development}"
PROD_CONTEXT="${2:-production}"

echo "=========================================="
echo "Registering Workload Clusters in Argo CD"
echo "=========================================="
echo "Development Context: ${DEV_CONTEXT}"
echo "Production Context:  ${PROD_CONTEXT}"
echo "=========================================="


if ! command -v argocd &> /dev/null; then
    echo "Error: 'argocd' CLI is not installed or not in PATH."
    exit 1
fi

if ! command -v kubectl &> /dev/null; then
    echo "Error: 'kubectl' CLI is not installed or not in PATH."
    exit 1
fi


echo ""
echo "-> Registering Development cluster..."
if argocd cluster add "${DEV_CONTEXT}" --name development --label environment=dev -y; then
    echo "Successfully registered development cluster with label environment=dev."
else
    echo "Warning: 'argocd cluster add --label' failed or is unsupported by CLI version. Attempting standard add and fallback secret labeling..."
    argocd cluster add "${DEV_CONTEXT}" --name development -y
fi


echo ""
echo "-> Registering Production cluster..."
if argocd cluster add "${PROD_CONTEXT}" --name production --label environment=prod -y; then
    echo "Successfully registered production cluster with label environment=prod."
else
    echo "Warning: 'argocd cluster add --label' failed or is unsupported by CLI version. Attempting standard add and fallback secret labeling..."
    argocd cluster add "${PROD_CONTEXT}" --name production -y
fi


echo ""
echo "-> Ensuring environment labels are set on cluster secrets..."
DEV_SECRET=$(kubectl -n argocd get secrets -l argocd.argoproj.io/secret-type=cluster -o jsonpath='{.items[?(@.data.name=="'$(echo -n "development" | base64)'")].metadata.name}' 2>/dev/null || true)
if [ -n "${DEV_SECRET}" ]; then
    kubectl -n argocd label secret "${DEV_SECRET}" environment=dev --overwrite
fi

PROD_SECRET=$(kubectl -n argocd get secrets -l argocd.argoproj.io/secret-type=cluster -o jsonpath='{.items[?(@.data.name=="'$(echo -n "production" | base64)'")].metadata.name}' 2>/dev/null || true)
if [ -n "${PROD_SECRET}" ]; then
    kubectl -n argocd label secret "${PROD_SECRET}" environment=prod --overwrite
fi


echo ""
echo "=========================================="
echo "Registered Argo CD Clusters:"
echo "=========================================="
argocd cluster list || kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster --show-labels

echo ""
echo "Cluster registration completed successfully."
