#!/usr/bin/env bash
# ========================================
# frappe-crm-erp - build.sh - START
# Baut das Custom-Image (Frappe + ERPNext, branch version-16, plus CRM und
# weitere Apps aus apps.json) aus dem offiziellen frappe_docker-Repo als
# Remote-Git-Build-Context. Kein Vendoring von frappe_docker noetig.
#
# Hinweis: frappe/frappe und frappe/erpnext werden bewusst auf einem fest
# versionierten Branch ("version-16") gehalten statt auf "develop" - so
# bleibt der Stack reproduzierbar und kompatibel zu den eigenen Apps
# (LeadScraper-Google, ecommerce_integrations), die ebenfalls auf v16
# laufen. frappe_docker selbst (dieses Tooling-Repo) hat dagegen keine
# versionierten Branches und nutzt "main" - daher FRAPPE_DOCKER_REF und
# FRAPPE_BRANCH bewusst unterschiedlich.
#
# Wichtig: BuildKit-Secrets (apps.json) fliessen bewusst NICHT in den
# Cache-Key ein - eine Aenderung an apps.json (z.B. neue App, neuer Branch-
# Stand) invalidiert den bench-init-Layer sonst NICHT automatisch, das alte
# Ergebnis wuerde stillschweigend weiterverwendet. Deshalb IMMER per
# CACHE_BUST erzwingen (siehe unten) - das ist extra fuer diesen Zweck in
# der Containerfile vorgesehen.
#
# Voraussetzung: Docker Engine v23+ (BuildKit-Secrets fuer apps.json).
# ========================================
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

FRAPPE_DOCKER_REF="${FRAPPE_DOCKER_REF:-main}"
FRAPPE_BRANCH="${FRAPPE_BRANCH:-version-16}"
FRAPPE_PATH="${FRAPPE_PATH:-https://github.com/frappe/frappe}"

docker build \
  --secret id=apps_json,src=apps.json \
  --build-arg FRAPPE_PATH="${FRAPPE_PATH}" \
  --build-arg FRAPPE_BRANCH="${FRAPPE_BRANCH}" \
  --build-arg CACHE_BUST="$(date +%s)" \
  --tag "${CUSTOM_IMAGE:-frappe-crm-erp}:${CUSTOM_TAG:-version-16}" \
  --file images/custom/Containerfile \
  "https://github.com/frappe/frappe_docker.git#${FRAPPE_DOCKER_REF}"
# ========================================
# frappe-crm-erp - build.sh - ENDE
# ========================================
