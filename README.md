# Entra ID Minimal App Management Permissions

This project demonstrates how to set up Microsoft Entra ID (Azure AD) service principals with **minimal permissions** required for CI/CD credential rotation scenarios.

## Overview

The setup creates two service principals:

- **CI Principal** (`<prefix>-ci`): Has minimal Graph API permissions to manage owned applications
- **APP Principal** (`<prefix>-app`): The target application whose credentials are rotated by CI

```mermaid
flowchart TB
    subgraph Setup["Initial Setup (Admin)"]
        A[create.sh] --> B[Create CI App Registration]
        A --> C[Create APP App Registration]
        B --> D[Create CI Service Principal]
        C --> E[Create APP Service Principal]
    end

    subgraph Permissions["Permission Configuration (Admin)"]
        F[grant-owner.sh] --> G[Grant Application.ReadWrite.OwnedBy]
        F --> H[Add CI as Owner of APP]
        I[grant-ci-password-rotation.sh] --> J[Grant Admin Consent]
    end

    subgraph Runtime["Runtime Operations (CI)"]
        K[login.sh] --> L[Get OAuth2 Token]
        L --> M[query-apps.sh]
        L --> N[recreate-app-credentials.sh]
        N --> O[Rotate APP Password via Graph API]
    end

    Setup --> Permissions
    Permissions --> Runtime
```

## High-Level Flow

| Step | Script                          | Purpose                                                               |
| ---- | ------------------------------- | --------------------------------------------------------------------- |
| 1    | `create.sh`                     | Create both service principals and generate initial credentials       |
| 2    | `login.sh`                      | Authenticate and obtain JWT access tokens                             |
| 3    | `grant-owner.sh`                | Grant CI the `Application.ReadWrite.OwnedBy` permission and ownership |
| 4    | `grant-ci-password-rotation.sh` | Ensure admin consent for credential rotation                          |
| 5    | `query-apps.sh`                 | Verify CI can query owned applications                                |
| 6    | `recreate-app-credentials.sh`   | Rotate APP credentials using CI token                                 |

## Orchestrator

Run the full setup automatically:

```bash
./orchestrator.sh <prefix>
# Example: ./orchestrator.sh minimal-sp
```

The orchestrator executes all scripts in sequence, validates permissions work, then re-creates credentials to ensure a clean final state.

---

## Detailed Script Documentation

### 1. `create.sh` — Create Service Principals

**Purpose:** Creates or retrieves two Entra ID app registrations and their service principals, generating client credentials for both.

**Usage:**

```bash
./create.sh [base-name]
# Default: minimal-sp
```

**Commands Executed:**

| Command                                          | Purpose                                  |
| ------------------------------------------------ | ---------------------------------------- |
| `az ad app list --display-name "$CI_APP_NAME"`   | Check if CI app registration exists      |
| `az ad app create --display-name "$CI_APP_NAME"` | Create CI app registration if not found  |
| `az ad sp list --filter "appId eq '$app_id'"`    | Check if service principal exists        |
| `az ad sp create --id "$app_id"`                 | Create service principal for app         |
| `az ad app credential reset --id "$CI_APP_ID"`   | Generate new client secret for CI app    |
| `az ad app list --display-name "$APP_NAME"`      | Check if APP app registration exists     |
| `az ad app create --display-name "$APP_NAME"`    | Create APP app registration if not found |
| `az ad app credential reset --id "$APP_ID"`      | Generate new client secret for APP app   |

**Output:** Creates `.env` file with:

```bash
CI_APP_NAME='<prefix>-ci'
CI_APP_ID='<guid>'
CI_SP_ID='<guid>'
CI_CLIENT_ID='<guid>'
CI_CLIENT_SECRET='<secret>'
CI_TENANT_ID='<guid>'
APP_NAME='<prefix>-app'
APP_ID='<guid>'
APP_SP_ID='<guid>'
APP_CLIENT_ID='<guid>'
APP_CLIENT_SECRET='<secret>'
APP_TENANT_ID='<guid>'
```

---

### 2. `login.sh` — Obtain Access Tokens

**Purpose:** Authenticates both service principals using OAuth2 client credentials flow and caches JWT tokens.

**Usage:**

```bash
./login.sh
```

**Commands Executed:**

| Command                                                                         | Purpose                     |
| ------------------------------------------------------------------------------- | --------------------------- |
| `curl -X POST "https://login.microsoftonline.com/$tenant_id/oauth2/v2.0/token"` | Request OAuth2 access token |

**Request Parameters:**

```
client_id=<CLIENT_ID>
client_secret=<CLIENT_SECRET>
scope=https://graph.microsoft.com/.default
grant_type=client_credentials
```

**Token Caching:** Tokens are cached in `.env` with expiration timestamps:

- `CI_ACCESS_TOKEN` / `CI_ACCESS_TOKEN_EXPIRES`
- `APP_ACCESS_TOKEN` / `APP_ACCESS_TOKEN_EXPIRES`

---

### 3. `grant-owner.sh` — Grant Ownership and API Permissions

**Purpose:** Grants the CI service principal:

1. The `Application.ReadWrite.OwnedBy` Microsoft Graph application permission
2. Ownership of the APP application registration

**Usage:**

```bash
./grant-owner.sh
```

**Commands Executed:**

| Command                                                                                                  | Purpose                                  |
| -------------------------------------------------------------------------------------------------------- | ---------------------------------------- |
| `az ad sp show --id "$GRAPH_APP_ID"`                                                                     | Get Microsoft Graph service principal ID |
| `az ad sp show --id "$GRAPH_APP_ID" --query "appRoles[?value=='Application.ReadWrite.OwnedBy']..."`      | Resolve the role ID for the permission   |
| `az ad app permission list --id "$CI_APP_ID"`                                                            | Check if permission already requested    |
| `az ad app permission add --id "$CI_APP_ID" --api "$GRAPH_APP_ID" --api-permissions "$MIN_ROLE_ID=Role"` | Add Graph API permission to CI app       |
| `az ad app permission admin-consent --id "$CI_APP_ID"`                                                   | Grant admin consent for the permission   |
| `az ad app owner list --id "$APP_ID"`                                                                    | Check current owners of APP              |
| `az ad app owner add --id "$APP_ID" --owner-object-id "$CI_SP_ID"`                                       | Add CI SP as owner of APP                |

**Key Constants:**

- `GRAPH_APP_ID`: `00000003-0000-0000-c000-000000000000` (Microsoft Graph)
- `MIN_ROLE_VALUE`: `Application.ReadWrite.OwnedBy`

---

### 4. `grant-ci-password-rotation.sh` — Enable Credential Rotation

**Purpose:** Ensures the CI app has the required permissions to rotate credentials on owned applications via Microsoft Graph API.

**Usage:**

```bash
./grant-ci-password-rotation.sh
```

**Commands Executed:**

| Command                                                                                                    | Purpose                    |
| ---------------------------------------------------------------------------------------------------------- | -------------------------- |
| `az ad sp show --id "$GRAPH_APP_ID" --query "appRoles[?value=='Application.ReadWrite.OwnedBy']..."`        | Resolve Graph role ID      |
| `az ad app permission list --id "$CI_APP_ID"`                                                              | Check existing permissions |
| `az ad app permission add --id "$CI_APP_ID" --api "$GRAPH_APP_ID" --api-permissions "$GRAPH_ROLE_ID=Role"` | Add permission if missing  |
| `az ad app permission admin-consent --id "$CI_APP_ID"`                                                     | Grant admin consent        |
| `az ad app owner list --id "$APP_ID"`                                                                      | Verify ownership           |
| `az ad app owner add --id "$APP_ID" --owner-object-id "$CI_SP_ID"`                                         | Add ownership if missing   |

---

### 5. `query-apps.sh` — Query Owned Applications

**Purpose:** Demonstrates querying Entra ID applications using the CI access token via Microsoft Graph API.

**Usage:**

```bash
./query-apps.sh [options]
  --all           Show all properties for each app
  --filter QUERY  Apply OData filter (e.g., "displayName eq 'MyApp'")
```

**Commands Executed:**

| Command                                                                   | Purpose                          |
| ------------------------------------------------------------------------- | -------------------------------- |
| `curl -X GET "https://graph.microsoft.com/v1.0/applications?$select=..."` | Query applications via Graph API |

**API Request:**

```
GET https://graph.microsoft.com/v1.0/applications
  ?$select=id,appId,displayName,createdDateTime,publisherDomain,signInAudience
Authorization: Bearer <CI_ACCESS_TOKEN>
```

---

### 6. `recreate-app-credentials.sh` — Rotate APP Credentials

**Purpose:** Rotates the APP application's client secret using the CI service principal's token. This is the core CI/CD use case.

**Usage:**

```bash
./recreate-app-credentials.sh
```

**Commands Executed:**

| Command                                                                                     | Purpose                             |
| ------------------------------------------------------------------------------------------- | ----------------------------------- |
| `curl -X POST "https://login.microsoftonline.com/$CI_TENANT_ID/oauth2/v2.0/token"`          | Get CI access token (if not cached) |
| `curl -X POST "https://graph.microsoft.com/v1.0/applications(appId='$APP_ID')/addPassword"` | Create new password credential      |

**API Request (Add Password):**

```
POST https://graph.microsoft.com/v1.0/applications(appId='<APP_ID>')/addPassword
Authorization: Bearer <CI_ACCESS_TOKEN>
Content-Type: application/json

{"passwordCredential":{"displayName":"rotated-by-ci"}}
```

**Output:** Updates `.env` with new APP credentials:

- `APP_CLIENT_SECRET` — The newly rotated secret

---

### 7. `create-app.sh` — Create Single App Registration (Standalone)

**Purpose:** Standalone script to create a single app registration (sibling utility).

**Usage:**

```bash
./create-app.sh [base-app-name]
```

**Commands Executed:**

| Command                                       | Purpose                 |
| --------------------------------------------- | ----------------------- |
| `az ad app list --display-name "$APP_NAME"`   | Check if app exists     |
| `az ad app create --display-name "$APP_NAME"` | Create app if not found |

---

## Security Model

```mermaid
flowchart LR
    subgraph "Minimal Permission Set"
        P[Application.ReadWrite.OwnedBy]
    end

    subgraph "CI Service Principal"
        CI[CI SP]
    end

    subgraph "Owned Applications"
        APP[APP Registration]
    end

    CI -->|has permission| P
    CI -->|is owner of| APP
    P -->|allows| Operations

    subgraph Operations
        Q[Query owned apps]
        R[Rotate credentials]
        U[Update owned apps]
    end
```

### Why This Approach?

| Traditional Approach             | Minimal Permissions Approach     |
| -------------------------------- | -------------------------------- |
| `Application.ReadWrite.All`      | `Application.ReadWrite.OwnedBy`  |
| Can modify ANY app in tenant     | Can only modify OWNED apps       |
| High blast radius if compromised | Limited blast radius             |
| Requires Global Admin consent    | Requires admin consent but safer |

---

## Prerequisites

- Azure CLI (`az`) installed and authenticated with admin privileges
- `jq` for JSON parsing
- `curl` for HTTP requests
- Entra ID tenant with admin consent rights

## Environment File (`.env`)

All scripts share state through the `.env` file:

```bash
# CI Service Principal
CI_APP_NAME='minimal-sp-ci'
CI_APP_ID='<app-registration-id>'
CI_SP_ID='<service-principal-object-id>'
CI_CLIENT_ID='<client-id>'
CI_CLIENT_SECRET='<client-secret>'
CI_TENANT_ID='<tenant-id>'
CI_ACCESS_TOKEN='<jwt-token>'
CI_ACCESS_TOKEN_EXPIRES='<unix-timestamp>'

# APP Service Principal
APP_NAME='minimal-sp-app'
APP_ID='<app-registration-id>'
APP_SP_ID='<service-principal-object-id>'
APP_CLIENT_ID='<client-id>'
APP_CLIENT_SECRET='<client-secret>'
APP_TENANT_ID='<tenant-id>'
APP_ACCESS_TOKEN='<jwt-token>'
APP_ACCESS_TOKEN_EXPIRES='<unix-timestamp>'
```

## License

MIT
