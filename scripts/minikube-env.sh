#!/usr/bin/env bash
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
export MINIKUBE_HOME="$REPO_ROOT/.minikube"
export KUBECONFIG="$REPO_ROOT/.kube/config"
