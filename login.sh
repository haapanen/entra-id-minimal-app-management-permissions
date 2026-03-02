#!/bin/bash
set -euo pipefail

# Script to login with both service principal credentials and get JWT access tokens
# Usage: ./login.sh

ENV_FILE=".env"

# Load credentials from .env
if [[ ! -f "$ENV_FILE" ]]; then
    echo "Error: $ENV_FILE not found. Please run ./create.sh first to create credentials."
    exit 1
fi

source "$ENV_FILE"

# Set defaults for optional token cache variables
CI_ACCESS_TOKEN="${CI_ACCESS_TOKEN:-}"
CI_ACCESS_TOKEN_EXPIRES="${CI_ACCESS_TOKEN_EXPIRES:-}"
APP_ACCESS_TOKEN="${APP_ACCESS_TOKEN:-}"
APP_ACCESS_TOKEN_EXPIRES="${APP_ACCESS_TOKEN_EXPIRES:-}"

# Verify all required credentials are present
if [[ -z "$CI_CLIENT_ID" || -z "$CI_CLIENT_SECRET" || -z "$CI_TENANT_ID" ]]; then
    echo "Error: Missing CI_* credentials in $ENV_FILE"
    exit 1
fi

if [[ -z "$APP_CLIENT_ID" || -z "$APP_CLIENT_SECRET" || -z "$APP_TENANT_ID" ]]; then
    echo "Error: Missing APP_* credentials in $ENV_FILE"
    exit 1
fi

CURRENT_TIME=$(date +%s)

get_or_refresh_token() {
    local prefix="$1"
    local client_id="$2"
    local client_secret="$3"
    local tenant_id="$4"
    local current_token="$5"
    local current_expires="$6"

    local token=""
    local expiration_time=""

    if [[ -n "$current_token" && -n "$current_expires" ]] && (( CURRENT_TIME < current_expires )); then
        echo "Using cached ${prefix} access token (expires at $(date -d @${current_expires}))"
        token="$current_token"
        expiration_time="$current_expires"
    else
        echo "Fetching new ${prefix} access token..."
        local response
        response=$(curl -s -X POST \
            "https://login.microsoftonline.com/$tenant_id/oauth2/v2.0/token" \
            -H "Content-Type: application/x-www-form-urlencoded" \
            -d "client_id=$client_id&client_secret=$client_secret&scope=https://graph.microsoft.com/.default&grant_type=client_credentials")

        token=$(echo "$response" | jq -r '.access_token // empty')
        local expires_in
        expires_in=$(echo "$response" | jq -r '.expires_in // empty')

        if [[ -z "$token" || -z "$expires_in" ]]; then
            echo "Error: Failed to get ${prefix} access token"
            echo "Response: $response"
            exit 1
        fi

        expires_in=$((expires_in - 60))
        expiration_time=$((CURRENT_TIME + expires_in))
        echo "${prefix} token obtained (expires at $(date -d @${expiration_time}))"
    fi

    echo "$token|$expiration_time"
}

CI_RESULT=$(get_or_refresh_token "CI" "$CI_CLIENT_ID" "$CI_CLIENT_SECRET" "$CI_TENANT_ID" "$CI_ACCESS_TOKEN" "$CI_ACCESS_TOKEN_EXPIRES")
CI_ACCESS_TOKEN=$(echo "$CI_RESULT" | tail -n 1 | cut -d'|' -f1)
CI_ACCESS_TOKEN_EXPIRES=$(echo "$CI_RESULT" | tail -n 1 | cut -d'|' -f2)

APP_RESULT=$(get_or_refresh_token "APP" "$APP_CLIENT_ID" "$APP_CLIENT_SECRET" "$APP_TENANT_ID" "$APP_ACCESS_TOKEN" "$APP_ACCESS_TOKEN_EXPIRES")
APP_ACCESS_TOKEN=$(echo "$APP_RESULT" | tail -n 1 | cut -d'|' -f1)
APP_ACCESS_TOKEN_EXPIRES=$(echo "$APP_RESULT" | tail -n 1 | cut -d'|' -f2)

# Update .env with both token sets
grep -vE '^(CI_ACCESS_TOKEN|CI_ACCESS_TOKEN_EXPIRES|APP_ACCESS_TOKEN|APP_ACCESS_TOKEN_EXPIRES)=' "$ENV_FILE" > "$ENV_FILE.tmp"
{
    echo "CI_ACCESS_TOKEN='$CI_ACCESS_TOKEN'"
    echo "CI_ACCESS_TOKEN_EXPIRES='$CI_ACCESS_TOKEN_EXPIRES'"
    echo "APP_ACCESS_TOKEN='$APP_ACCESS_TOKEN'"
    echo "APP_ACCESS_TOKEN_EXPIRES='$APP_ACCESS_TOKEN_EXPIRES'"
} >> "$ENV_FILE.tmp"
mv "$ENV_FILE.tmp" "$ENV_FILE"

echo ""
echo "Saved CI_* and APP_* access tokens to $ENV_FILE"
echo ""
echo "=== CI Access Token ==="
echo "$CI_ACCESS_TOKEN"
echo ""
echo "=== APP Access Token ==="
echo "$APP_ACCESS_TOKEN"
