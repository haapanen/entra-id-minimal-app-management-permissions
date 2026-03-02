#!/bin/bash
set -euo pipefail

# Script to query Entra ID applications using JWT token from login.sh
# Usage: ./query-apps.sh [options]
# Options:
#   --all           Show all properties for each app
#   --filter QUERY  Apply OData filter (e.g., "displayName eq 'MyApp'")

ENV_FILE=".env"
SHOW_ALL=false
FILTER=""

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --all)
            SHOW_ALL=true
            shift
            ;;
        --filter)
            FILTER="$2"
            shift 2
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Load credentials to check if we have a token cached
if [[ ! -f "$ENV_FILE" ]]; then
    echo "Error: $ENV_FILE not found. Please run ./create.sh first, then ./login.sh to obtain a token."
    exit 1
fi

source "$ENV_FILE"

# Get access token (from cache or by calling login.sh)
if [[ -z "${CI_ACCESS_TOKEN:-}" ]]; then
    echo "No cached token found. Fetching new token..."
    ./login.sh >/dev/null
    source "$ENV_FILE"
    
    if [[ -z "$CI_ACCESS_TOKEN" ]]; then
        echo "Error: Failed to obtain access token"
        exit 1
    fi
fi

echo "Querying Entra ID applications..."
echo ""

# Build query parameters
QUERY_PARAMS="\$select=id,appId,displayName,createdDateTime,publisherDomain,signInAudience"

if [[ -n "$FILTER" ]]; then
    QUERY_PARAMS="$QUERY_PARAMS&\$filter=$FILTER"
fi

# Query Microsoft Graph API for applications
RESPONSE=$(curl -s -X GET \
    "https://graph.microsoft.com/v1.0/applications?$QUERY_PARAMS" \
    -H "Authorization: Bearer $CI_ACCESS_TOKEN" \
    -H "Content-Type: application/json")

# Check if request was successful
if echo "$RESPONSE" | jq -e '.error' >/dev/null 2>&1; then
    echo "Error querying applications:"
    echo "$RESPONSE" | jq '.error'
    exit 1
fi

# Extract and display applications
APPS=$(echo "$RESPONSE" | jq -r '.value | length')
echo "Found $APPS application(s)"
echo ""

if [[ "$SHOW_ALL" == "true" ]]; then
    echo "$RESPONSE" | jq '.value[]'
else
    # Display in formatted table
    if [[ "$APPS" -gt 0 ]]; then
        echo "$RESPONSE" | jq -r '.value[] | "\(.displayName) (\(.appId))"' | while read -r app; do
            echo "  • $app"
        done
        echo ""
        echo "Run with --all flag to see all properties"
    fi
fi
