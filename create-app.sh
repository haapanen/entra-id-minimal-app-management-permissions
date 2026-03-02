#!/bin/bash
set -euo pipefail

# Script to create or get a sibling app registration named <base-name>-app
# Usage: ./create-app.sh [base-app-name]

BASE_NAME="${1:-minimal-sp}"
APP_NAME="${BASE_NAME}-app"

echo "Looking for existing app registration: $APP_NAME"

APP_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv 2>/dev/null || true)

if [[ -n "$APP_ID" && "$APP_ID" != "None" ]]; then
    echo "App registration already exists with App ID: $APP_ID"
else
    echo "Creating new app registration: $APP_NAME"
    APP_ID=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)
    echo "Created app registration with App ID: $APP_ID"
fi

echo ""
echo "=== Summary ==="
echo "App Name:      $APP_NAME"
echo "App ID:        $APP_ID"
