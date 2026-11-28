#!/usr/bin/env bash

set -euo pipefail

echo "=== Installing Metrics Server ==="

kubectl apply -f \
  https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

if ! kubectl -n kube-system get deployment metrics-server \
  -o jsonpath='{.spec.template.spec.containers[0].args}' \
  | grep -q -- '--kubelet-insecure-tls'; then

  kubectl patch deployment metrics-server \
    -n kube-system \
    --type=json \
    -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
fi

kubectl -n kube-system rollout status \
  deployment/metrics-server --timeout=180s

echo "=== Configuring Cilium ==="

helm repo add cilium https://helm.cilium.io/ --force-update
helm repo update

helm upgrade cilium cilium/cilium \
  --version 1.20.3 \
  --namespace kube-system \
  --reuse-values \
  --set ingressController.enabled=true \
  --set ingressController.loadbalancerMode=shared \
  --set nodeIPAM.enabled=true \
  --set defaultLBServiceIPAM=nodeipam

kubectl -n kube-system rollout restart deployment/cilium-operator

kubectl -n kube-system rollout status deployment/cilium-operator --timeout=180s
kubectl -n kube-system rollout status daemonset/cilium --timeout=180s
kubectl -n kube-system rollout status daemonset/cilium-envoy --timeout=180s

echo "=== Checking infrastructure ==="

kubectl get nodes
kubectl get ingressclass
kubectl get svc -n kube-system
kubectl get apiservice v1beta1.metrics.k8s.io

echo "=== Infrastructure setup completed ==="
