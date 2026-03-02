#!/bin/bash
set -euo pipefail

# Script to recreate APP client credentials using CI client credentials from .env
# Usage: ./recreate-app-credentials.sh

ENV_FILE=".env"

if [[ $# -ne 0 ]]; then
    echo "Usage: ./recreate-app-credentials.sh"
    exit 1
fi

if [[ ! -f "$ENV_FILE" ]]; then
    echo "Error: $ENV_FILE not found. Please run ./create.sh first."
    exit 1
fi

source "$ENV_FILE"

if [[ -z "${CI_CLIENT_ID:-}" || -z "${CI_CLIENT_SECRET:-}" || -z "${CI_TENANT_ID:-}" ]]; then
    echo "Error: Missing CI_* credentials in $ENV_FILE"
    exit 1
fi

if [[ -z "${APP_ID:-}" ]]; then
    echo "Error: Missing APP_ID in $ENV_FILE"
    exit 1
fi

CURRENT_TIME=$(date +%s)
CI_ACCESS_TOKEN_LOCAL="${CI_ACCESS_TOKEN:-}"
CI_ACCESS_TOKEN_EXPIRES_LOCAL="${CI_ACCESS_TOKEN_EXPIRES:-}"

fetch_ci_token() {
    echo "Fetching CI access token with client credentials..."
    TOKEN_RESPONSE=$(curl -sS -X POST \
        "https://login.microsoftonline.com/$CI_TENANT_ID/oauth2/v2.0/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "client_id=$CI_CLIENT_ID&client_secret=$CI_CLIENT_SECRET&scope=https://graph.microsoft.com/.default&grant_type=client_credentials")

    CI_ACCESS_TOKEN_LOCAL=$(echo "$TOKEN_RESPONSE" | jq -r '.access_token // empty')
    EXPIRES_IN=$(echo "$TOKEN_RESPONSE" | jq -r '.expires_in // empty')

    if [[ -z "$CI_ACCESS_TOKEN_LOCAL" || -z "$EXPIRES_IN" ]]; then
        echo "Error: Failed to get CI access token"
        echo "Response: $TOKEN_RESPONSE"
        exit 1
    fi

    EXPIRES_IN=$((EXPIRES_IN - 60))
    CI_ACCESS_TOKEN_EXPIRES_LOCAL=$((CURRENT_TIME + EXPIRES_IN))
}

if [[ -n "$CI_ACCESS_TOKEN_LOCAL" && -n "$CI_ACCESS_TOKEN_EXPIRES_LOCAL" ]] && (( CURRENT_TIME < CI_ACCESS_TOKEN_EXPIRES_LOCAL )); then
    echo "Using cached CI access token"
else
    fetch_ci_token
fi

echo "Recreating APP credentials for appId=$APP_ID using CI credentials"

rotate_password() {
    curl -sS -X POST \
        "https://graph.microsoft.com/v1.0/applications(appId='$APP_ID')/addPassword" \
        -H "Authorization: Bearer $CI_ACCESS_TOKEN_LOCAL" \
        -H "Content-Type: application/json" \
        -d '{"passwordCredential":{"displayName":"rotated-by-ci"}}'
}

PASSWORD_RESPONSE=$(rotate_password)

ERROR_CODE=$(echo "$PASSWORD_RESPONSE" | jq -r '.error.code // empty')
if [[ "$ERROR_CODE" == "Authorization_RequestDenied" ]]; then
    echo "Authorization denied with current token. Refreshing CI token and retrying once..."
    CURRENT_TIME=$(date +%s)
    fetch_ci_token
    PASSWORD_RESPONSE=$(rotate_password)
fi

if echo "$PASSWORD_RESPONSE" | jq -e '.error' >/dev/null 2>&1; then
    echo "Error rotating APP credentials with CI token:"
    echo "$PASSWORD_RESPONSE" | jq '.error'
    exit 1
fi

APP_CLIENT_ID="$APP_ID"
APP_CLIENT_SECRET=$(echo "$PASSWORD_RESPONSE" | jq -r '.secretText // empty')
APP_TENANT_ID="${APP_TENANT_ID:-$CI_TENANT_ID}"

if [[ -z "$APP_CLIENT_ID" || -z "$APP_CLIENT_SECRET" || -z "$APP_TENANT_ID" ]]; then
    echo "Error: Failed to recreate APP credentials"
    echo "Response: $PASSWORD_RESPONSE"
    exit 1
fi

grep -vE '^(CI_ACCESS_TOKEN|CI_ACCESS_TOKEN_EXPIRES|APP_ID|APP_NAME|APP_CLIENT_ID|APP_CLIENT_SECRET|APP_TENANT_ID|APP_ACCESS_TOKEN|APP_ACCESS_TOKEN_EXPIRES)=' "$ENV_FILE" > "$ENV_FILE.tmp"
{
    echo "CI_ACCESS_TOKEN='$CI_ACCESS_TOKEN_LOCAL'"
    echo "CI_ACCESS_TOKEN_EXPIRES='$CI_ACCESS_TOKEN_EXPIRES_LOCAL'"
    echo "APP_ID='$APP_ID'"
    echo "APP_NAME='${APP_NAME:-}'"
    echo "APP_CLIENT_ID='$APP_CLIENT_ID'"
    echo "APP_CLIENT_SECRET='$APP_CLIENT_SECRET'"
    echo "APP_TENANT_ID='$APP_TENANT_ID'"
} >> "$ENV_FILE.tmp"
mv "$ENV_FILE.tmp" "$ENV_FILE"

echo "Recreated APP credentials and updated $ENV_FILE"
echo "Cleared stale APP access token cache entries (if present)."

echo ""
echo "=== APP Principal (updated) ==="
echo "App Name:      ${APP_NAME:-<not-set>}"
echo "App ID:        $APP_ID"
echo "Client ID:     $APP_CLIENT_ID"
echo "Tenant ID:     $APP_TENANT_ID"
