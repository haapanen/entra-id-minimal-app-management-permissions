#!/bin/bash
set -euo pipefail

# Script to create or get two service principals with minimal access rights on Entra ID
# Usage: ./create.sh [base-name]

BASE_NAME="${1:-minimal-sp}"
CI_APP_NAME="${BASE_NAME}-ci"
APP_APP_NAME="${BASE_NAME}-app"
ENV_FILE=".env"

ensure_app_and_sp() {
    local display_name="$1"
    local app_id=""
    local sp_id=""

    echo "Looking for existing app registration: $display_name"
    app_id=$(az ad app list --display-name "$display_name" --query "[0].appId" -o tsv 2>/dev/null || true)

    if [[ -n "$app_id" && "$app_id" != "None" ]]; then
        echo "App registration already exists with App ID: $app_id"
    else
        echo "Creating new app registration: $display_name"
        app_id=$(az ad app create --display-name "$display_name" --query appId -o tsv)
        echo "Created app registration with App ID: $app_id"
    fi

    sp_id=$(az ad sp list --filter "appId eq '$app_id'" --query "[0].id" -o tsv 2>/dev/null || true)
    if [[ -n "$sp_id" && "$sp_id" != "None" ]]; then
        echo "Service principal already exists with Object ID: $sp_id"
    else
        echo "Creating service principal for app: $display_name"
        sp_id=$(az ad sp create --id "$app_id" --query id -o tsv)
        echo "Created service principal with Object ID: $sp_id"
    fi

    echo "$app_id|$sp_id"
}

echo "Creating or loading CI service principal: $CI_APP_NAME"
CI_IDS=$(ensure_app_and_sp "$CI_APP_NAME")
CI_APP_ID=$(echo "$CI_IDS" | tail -n 1 | cut -d'|' -f1)
CI_SP_ID=$(echo "$CI_IDS" | tail -n 1 | cut -d'|' -f2)

echo "Creating credentials for app: $CI_APP_NAME"
CI_CREDS=$(az ad app credential reset --id "$CI_APP_ID" --display-name "$CI_APP_NAME" --query "{clientId:appId, clientSecret:password, tenantId:tenant}" -o json)
CI_CLIENT_ID=$(echo "$CI_CREDS" | jq -r '.clientId')
CI_CLIENT_SECRET=$(echo "$CI_CREDS" | jq -r '.clientSecret')
CI_TENANT_ID=$(echo "$CI_CREDS" | jq -r '.tenantId')

echo ""
echo "Creating or loading APP service principal: $APP_APP_NAME"
APP_IDS=$(ensure_app_and_sp "$APP_APP_NAME")
APP_ID=$(echo "$APP_IDS" | tail -n 1 | cut -d'|' -f1)
APP_SP_ID=$(echo "$APP_IDS" | tail -n 1 | cut -d'|' -f2)

echo "Creating credentials for app: $APP_APP_NAME"
APP_CREDS=$(az ad app credential reset --id "$APP_ID" --display-name "$APP_APP_NAME" --query "{clientId:appId, clientSecret:password, tenantId:tenant}" -o json)
APP_CLIENT_ID=$(echo "$APP_CREDS" | jq -r '.clientId')
APP_CLIENT_SECRET=$(echo "$APP_CREDS" | jq -r '.clientSecret')
APP_TENANT_ID=$(echo "$APP_CREDS" | jq -r '.tenantId')

cat > "$ENV_FILE" <<EOF
CI_APP_NAME='$CI_APP_NAME'
CI_APP_ID='$CI_APP_ID'
CI_SP_ID='$CI_SP_ID'
CI_CLIENT_ID='$CI_CLIENT_ID'
CI_CLIENT_SECRET='$CI_CLIENT_SECRET'
CI_TENANT_ID='$CI_TENANT_ID'
APP_NAME='$APP_APP_NAME'
APP_ID='$APP_ID'
APP_SP_ID='$APP_SP_ID'
APP_CLIENT_ID='$APP_CLIENT_ID'
APP_CLIENT_SECRET='$APP_CLIENT_SECRET'
APP_TENANT_ID='$APP_TENANT_ID'
EOF
echo "Saved CI_* and APP_* credentials to $ENV_FILE"

echo ""
echo "=== CI Principal ==="
echo "App Name:      $CI_APP_NAME"
echo "App ID:        $CI_APP_ID"
echo "SP Object ID:  $CI_SP_ID"
echo "Client ID:     $CI_CLIENT_ID"
echo "Tenant ID:     $CI_TENANT_ID"

echo ""
echo "=== APP Principal ==="
echo "App Name:      $APP_APP_NAME"
echo "App ID:        $APP_ID"
echo "SP Object ID:  $APP_SP_ID"
echo "Client ID:     $APP_CLIENT_ID"
echo "Tenant ID:     $APP_TENANT_ID"

echo ""
echo "Both service principals have minimal permissions (no API permissions or roles assigned)."

