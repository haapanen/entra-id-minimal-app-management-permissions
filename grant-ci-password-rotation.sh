#!/bin/bash
set -euo pipefail

# Script to grant the CI app the minimum Graph access needed to rotate APP credentials.
# Usage: ./grant-ci-password-rotation.sh

ENV_FILE=".env"

if [[ $# -ne 0 ]]; then
    echo "Usage: ./grant-ci-password-rotation.sh"
    exit 1
fi

if [[ ! -f "$ENV_FILE" ]]; then
    echo "Error: $ENV_FILE not found. Please run ./create.sh first."
    exit 1
fi

source "$ENV_FILE"

if [[ -z "${CI_APP_ID:-}" ]]; then
    echo "Error: Missing CI_APP_ID in $ENV_FILE"
    exit 1
fi

if [[ -z "${CI_SP_ID:-}" ]]; then
    echo "Error: Missing CI_SP_ID in $ENV_FILE"
    exit 1
fi

if [[ -z "${APP_ID:-}" ]]; then
    echo "Error: Missing APP_ID in $ENV_FILE"
    exit 1
fi

CI_NAME="${CI_APP_NAME:-ci-app}"
APP_NAME_DISPLAY="${APP_NAME:-app}"

GRAPH_APP_ID="00000003-0000-0000-c000-000000000000"
GRAPH_ROLE_VALUE="Application.ReadWrite.OwnedBy"

GRAPH_ROLE_ID=$(az ad sp show --id "$GRAPH_APP_ID" --query "appRoles[?value=='$GRAPH_ROLE_VALUE' && contains(allowedMemberTypes, 'Application')].id | [0]" -o tsv)

if [[ -z "$GRAPH_ROLE_ID" || "$GRAPH_ROLE_ID" == "None" ]]; then
    echo "Error: Could not resolve Graph app role $GRAPH_ROLE_VALUE"
    exit 1
fi

echo "Ensuring $CI_NAME has Graph application permission: $GRAPH_ROLE_VALUE"

HAS_ROLE=$(az ad app permission list --id "$CI_APP_ID" --query "[?resourceAppId=='$GRAPH_APP_ID'].resourceAccess[?id=='$GRAPH_ROLE_ID' && type=='Role'] | [] | length(@)" -o tsv)

if [[ "$HAS_ROLE" == "0" ]]; then
    az ad app permission add --id "$CI_APP_ID" --api "$GRAPH_APP_ID" --api-permissions "$GRAPH_ROLE_ID=Role"
    echo "Added Graph application permission: $GRAPH_ROLE_VALUE"
else
    echo "No change needed: $GRAPH_ROLE_VALUE already requested"
fi

echo "Ensuring admin consent is granted for $CI_NAME"
az ad app permission admin-consent --id "$CI_APP_ID"
echo "Admin consent granted"

echo "Ensuring $CI_NAME is owner of $APP_NAME_DISPLAY"

ALREADY_OWNER=$(az ad app owner list --id "$APP_ID" --query "[?id=='$CI_SP_ID'] | length(@)" -o tsv)

if [[ "$ALREADY_OWNER" == "1" ]]; then
    echo "No change needed: $CI_NAME is already an owner of $APP_NAME_DISPLAY"
else
    az ad app owner add --id "$APP_ID" --owner-object-id "$CI_SP_ID"
    echo "Granted owner: $CI_NAME -> $APP_NAME_DISPLAY"
fi

echo "Done: CI app can rotate password for owned app via Graph addPassword/removePassword"
