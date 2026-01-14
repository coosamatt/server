# Tronbyt Server → SaaS Migration Plan
## DigitalOcean App Platform + React Native Mobile App

## Executive Summary

This document outlines the transformation of Tronbyt Server from a self-hosted, single-instance application into a scalable SaaS product hosted on DigitalOcean App Platform with a React Native mobile app for device management.

---

## Phase 1: Infrastructure & Database Migration

### 1.1 Database Migration: SQLite → PostgreSQL

**Current State:**
- SQLite database with JSON blob storage (`json_data` table)
- User data stored as serialized JSON
- Schema migrations handled in Python code

**Required Changes:**

1. **Database Abstraction Layer**
   - Create `tronbyt_server/db/postgres.py` with PostgreSQL connection pool
   - Create `tronbyt_server/db/base.py` with abstract database interface
   - Refactor `db.py` to use database abstraction (support both SQLite and PostgreSQL during migration)
   - Use SQLAlchemy or asyncpg for PostgreSQL connections

2. **Schema Redesign**
   - **Users Table**: Normalize user data (no JSON blobs)
     ```sql
     CREATE TABLE users (
         id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
         username VARCHAR(255) UNIQUE NOT NULL,
         email VARCHAR(255) UNIQUE NOT NULL,
         password_hash VARCHAR(255) NOT NULL,
         api_key VARCHAR(32) UNIQUE NOT NULL,
         theme_preference VARCHAR(10) DEFAULT 'system',
         subscription_plan VARCHAR(50) DEFAULT 'free',
         subscription_status VARCHAR(50) DEFAULT 'active',
         created_at TIMESTAMP DEFAULT NOW(),
         updated_at TIMESTAMP DEFAULT NOW(),
         email_verified BOOLEAN DEFAULT FALSE,
         onboarding_completed BOOLEAN DEFAULT FALSE
     );
     ```
   
   - **Devices Table**: Separate table for devices
     ```sql
     CREATE TABLE devices (
         id VARCHAR(8) PRIMARY KEY,
         user_id UUID REFERENCES users(id) ON DELETE CASCADE,
         name VARCHAR(255),
         type VARCHAR(50),
         api_key VARCHAR(32) UNIQUE,
         brightness INTEGER DEFAULT 100,
         night_mode_enabled BOOLEAN DEFAULT FALSE,
         -- ... all device fields
         created_at TIMESTAMP DEFAULT NOW(),
         updated_at TIMESTAMP DEFAULT NOW()
     );
     ```
   
   - **Apps Table**: Separate table for app installations
     ```sql
     CREATE TABLE apps (
         id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
         device_id VARCHAR(8) REFERENCES devices(id) ON DELETE CASCADE,
         iname VARCHAR(255) NOT NULL,
         name VARCHAR(255) NOT NULL,
         enabled BOOLEAN DEFAULT TRUE,
         -- ... all app fields as columns
         config JSONB,
         created_at TIMESTAMP DEFAULT NOW(),
         updated_at TIMESTAMP DEFAULT NOW(),
         UNIQUE(device_id, iname)
     );
     ```
   
   - **Subscriptions Table**: For billing
   - **Audit Logs Table**: For compliance and debugging

3. **Migration Script**
   - Create `scripts/migrate_sqlite_to_postgres.py`
   - Read SQLite JSON blobs, parse, and insert into normalized tables
   - Handle data validation and error recovery
   - Support rollback mechanism

4. **Connection Management**
   - Use connection pooling (SQLAlchemy pool or asyncpg)
   - Environment variable: `DATABASE_URL` (PostgreSQL connection string)
   - Support read replicas for scaling

### 1.2 File Storage Migration: Local Filesystem → Object Storage

**Current State:**
- Files stored in local directories:
  - `users/{username}/apps/` - User uploaded apps
  - `data/webp/{device_id}/` - Rendered WebP images
  - `data/system-apps/` - System apps repository
  - `data/apps/` - App preview images
  - `data/firmware/` - Firmware binaries

**Required Changes:**

1. **Storage Abstraction Layer**
   - Create `tronbyt_server/storage/` module
   - Abstract storage interface (local, S3-compatible, DigitalOcean Spaces)
   - Use `boto3` or `aioboto3` for S3-compatible storage
   - Environment variable: `STORAGE_TYPE` (local/spaces), `SPACES_ENDPOINT`, `SPACES_KEY`, `SPACES_SECRET`, `SPACES_BUCKET`

2. **File Path Structure in Object Storage**
   ```
   {bucket}/
   ├── users/{user_id}/apps/{app_name}.star
   ├── devices/{device_id}/webp/{app}-{iname}.webp
   ├── devices/{device_id}/webp/pushed/{installation_id}.webp
   ├── system-apps/{app_name}/{app_name}.star
   ├── previews/{app_name}.webp
   └── firmware/{firmware_version}.bin
   ```

3. **CDN Integration**
   - Use DigitalOcean Spaces CDN for WebP images
   - Generate signed URLs for private content
   - Cache public assets (system apps, previews)

4. **Refactor File Operations**
   - Replace all `Path.write_bytes()` with storage abstraction
   - Replace all `Path.read_bytes()` with storage abstraction
   - Update `get_device_webp_dir()`, `save_user_app()`, etc.

### 1.3 DigitalOcean App Platform Configuration

**App Spec (`app.yaml` or via UI):**
```yaml
name: tronbyt-server
region: nyc
services:
  - name: api
    github:
      repo: your-org/tronbyt-server
      branch: main
      deploy_on_push: true
    dockerfile_path: ./Dockerfile
    instance_count: 2
    instance_size_slug: professional-xs
    envs:
      - key: DATABASE_URL
        scope: RUN_TIME
        value: ${db.DATABASE_URL}
      - key: REDIS_URL
        scope: RUN_TIME
        value: ${redis.REDIS_URL}
      - key: SPACES_ENDPOINT
        scope: RUN_TIME
        value: ${spaces.SPACES_ENDPOINT}
      - key: SPACES_KEY
        scope: RUN_TIME
        value: ${spaces.SPACES_KEY}
        type: SECRET
      - key: SPACES_SECRET
        scope: RUN_TIME
        value: ${spaces.SPACES_SECRET}
        type: SECRET
      - key: SECRET_KEY
        scope: RUN_TIME
        value: ${app.SECRET_KEY}
        type: SECRET
    health_check:
      http_path: /health
    routes:
      - path: /
    cors:
      allow_origins:
        - https://app.tronbyt.com
        - https://*.tronbyt.com
      allow_methods:
        - GET
        - POST
        - PUT
        - PATCH
        - DELETE
      allow_headers:
        - Authorization
        - Content-Type

databases:
  - name: db
    engine: PG
    version: "15"
    production: true
    cluster_name: tronbyt-db-cluster

redis:
  - name: redis
    plan: basic
    production: true
```

**Managed Services:**
- PostgreSQL database cluster (managed)
- Redis cluster (managed, for caching and sync)
- DigitalOcean Spaces (object storage)

---

## Phase 2: Multi-Tenancy & Security Enhancements

### 2.1 Tenant Isolation

**Current State:**
- Users can only see their own devices (good)
- But no hard isolation at database level
- Admin can see all users

**Required Changes:**

1. **Row-Level Security (PostgreSQL)**
   - Enable RLS on all tables
   - Policies: Users can only access their own data
   - Admin role with elevated permissions

2. **API Key Scoping**
   - Device-level API keys (existing)
   - User-level API keys (existing)
   - Add organization/team support (future)

3. **Audit Logging**
   - Log all data access
   - Track API usage per user
   - Compliance logging (GDPR, etc.)

### 2.2 Authentication Enhancements

**Current State:**
- Basic username/password
- Session-based web auth
- API key auth

**Required Changes:**

1. **Email Verification**
   - Add `email_verified` field
   - Send verification emails (using SendGrid, Mailgun, or DO's email service)
   - Require verification before full access

2. **Password Reset**
   - Forgot password flow
   - Secure token-based reset
   - Email notifications

3. **Two-Factor Authentication (2FA)**
   - Optional TOTP support
   - Backup codes
   - SMS option (future)

4. **OAuth/SSO (Future)**
   - Google OAuth
   - GitHub OAuth
   - Enterprise SSO (SAML)

5. **Session Management**
   - JWT tokens for API
   - Refresh tokens
   - Device management (view/revoke sessions)

### 2.3 Rate Limiting & API Quotas

**Required Changes:**

1. **Rate Limiting**
   - Use Redis for rate limiting
   - Per-user, per-endpoint limits
   - Different limits per subscription tier

2. **API Usage Tracking**
   - Track API calls per user
   - Monthly usage limits based on plan
   - Usage dashboard

---

## Phase 3: Billing & Subscription Management

### 3.1 Subscription Plans

**Plans Structure:**
```python
PLANS = {
    "free": {
        "devices": 1,
        "apps_per_device": 5,
        "api_calls_per_month": 1000,
        "storage_mb": 100,
        "features": ["basic_apps", "web_ui"]
    },
    "starter": {
        "devices": 3,
        "apps_per_device": 20,
        "api_calls_per_month": 10000,
        "storage_mb": 1000,
        "features": ["all_apps", "web_ui", "api_access", "email_support"]
    },
    "pro": {
        "devices": 10,
        "apps_per_device": 50,
        "api_calls_per_month": 100000,
        "storage_mb": 10000,
        "features": ["all_apps", "web_ui", "api_access", "priority_support", "custom_apps"]
    },
    "enterprise": {
        "devices": -1,  # unlimited
        "apps_per_device": -1,
        "api_calls_per_month": -1,
        "storage_mb": -1,
        "features": ["all", "sso", "dedicated_support", "sla"]
    }
}
```

### 3.2 Payment Integration

**Required Changes:**

1. **Stripe Integration**
   - Use Stripe for payments
   - Subscription management
   - Webhook handling for payment events
   - Invoice generation

2. **Subscription Model**
   - Monthly/annual billing
   - Trial periods
   - Upgrade/downgrade flows
   - Prorated billing

3. **Usage-Based Billing (Future)**
   - Overage charges for API calls
   - Storage overage
   - Device overage

4. **Subscription Management API**
   - `GET /v1/subscription` - Get current plan
   - `POST /v1/subscription/upgrade` - Upgrade plan
   - `GET /v1/subscription/usage` - Get usage stats
   - `POST /v1/subscription/cancel` - Cancel subscription

### 3.3 Plan Enforcement

**Required Changes:**

1. **Middleware for Plan Checks**
   - Check device limits before device creation
   - Check app limits before app installation
   - Check API quotas on each API call
   - Return appropriate error messages

2. **Grace Periods**
   - Allow temporary overages
   - Notify users approaching limits
   - Auto-downgrade or suspend after grace period

---

## Phase 4: User Experience Improvements

### 4.1 Onboarding Flow

**Required Changes:**

1. **First-Time User Experience**
   - Welcome screen after registration
   - Step-by-step device setup wizard
   - Interactive tutorial
   - Sample apps pre-installed

2. **Onboarding Checklist**
   - Verify email
   - Add first device
   - Install first app
   - Configure device settings
   - Complete profile

3. **Help & Documentation**
   - In-app help tooltips
   - Video tutorials
   - Knowledge base integration
   - Contextual help

### 4.2 Simplified UI for Non-Technical Users

**Required Changes:**

1. **Dashboard Redesign**
   - Visual device cards with live previews
   - Drag-and-drop app ordering
   - One-click app installation
   - Simplified settings (hide advanced options)

2. **App Discovery**
   - App store-like interface
   - Categories and tags
   - Search and filters
   - Featured apps
   - Recently added apps

3. **Device Setup Wizard**
   - Step-by-step firmware generation
   - QR code for easy device pairing
   - Automatic WiFi configuration
   - Connection testing

4. **Error Messages**
   - User-friendly error messages
   - Actionable suggestions
   - Support contact information
   - Error recovery flows

### 4.3 Notifications & Alerts

**Required Changes:**

1. **Email Notifications**
   - Device offline alerts
   - App rendering failures
   - Subscription reminders
   - Security alerts (new login, etc.)

2. **In-App Notifications**
   - Notification center
   - Real-time alerts
   - Action items

3. **Push Notifications (Mobile)**
   - Device status changes
   - App updates
   - System alerts

---

## Phase 5: Mobile API Enhancements

### 5.1 Enhanced REST API for Mobile

**Current State:**
- Basic API exists (`/v0/*`)
- Device and app management
- Image pushing

**Required Changes:**

1. **New API Version (`/v1/*`)**
   - Improved response formats
   - Pagination support
   - Filtering and sorting
   - Bulk operations

2. **New Endpoints Needed:**
   ```
   # User Management
   GET    /v1/me                    # Get current user
   PATCH  /v1/me                     # Update profile
   GET    /v1/me/devices            # List user's devices
   
   # Device Management (enhanced)
   POST   /v1/devices                # Create device
   GET    /v1/devices/{id}           # Get device details
   PATCH  /v1/devices/{id}           # Update device
   DELETE /v1/devices/{id}           # Delete device
   GET    /v1/devices/{id}/status    # Get device status (online/offline)
   GET    /v1/devices/{id}/apps      # List apps on device
   
   # App Management (enhanced)
   GET    /v1/apps                  # Browse available apps (system + user)
   GET    /v1/apps/{id}             # Get app details
   POST   /v1/devices/{id}/apps     # Install app on device
   PATCH  /v1/devices/{id}/apps/{installation_id}  # Update app
   DELETE /v1/devices/{id}/apps/{installation_id}   # Remove app
   
   # App Store
   GET    /v1/app-store             # Browse app store
   GET    /v1/app-store/categories  # Get categories
   GET    /v1/app-store/featured     # Featured apps
   GET    /v1/app-store/search      # Search apps
   
   # Analytics
   GET    /v1/devices/{id}/analytics # Device usage analytics
   GET    /v1/usage                  # User usage stats
   
   # Notifications
   GET    /v1/notifications          # Get notifications
   POST   /v1/notifications/{id}/read # Mark as read
   ```

3. **WebSocket Enhancements**
   - Real-time device status updates
   - App rendering progress
   - Notification delivery

4. **File Upload API**
   - Multipart upload for large files
   - Progress tracking
   - Chunked uploads

### 5.2 API Authentication for Mobile

**Required Changes:**

1. **JWT Tokens**
   - Access tokens (short-lived)
   - Refresh tokens (long-lived)
   - Token rotation

2. **OAuth2 Flow**
   - Authorization code flow
   - PKCE for mobile security

3. **Device Registration**
   - QR code scanning for device pairing
   - Automatic API key generation
   - Device naming

---

## Phase 6: React Native Mobile App

### 6.1 App Architecture

**Tech Stack:**
- React Native (Expo or bare)
- TypeScript
- React Navigation
- React Query (data fetching)
- Zustand or Redux (state management)
- React Native Paper or NativeBase (UI components)

**Project Structure:**
```
tronbyt-mobile/
├── src/
│   ├── api/              # API client
│   ├── components/       # Reusable components
│   ├── screens/          # Screen components
│   ├── navigation/       # Navigation setup
│   ├── store/            # State management
│   ├── hooks/            # Custom hooks
│   ├── utils/            # Utilities
│   └── types/            # TypeScript types
├── assets/               # Images, fonts
└── app.json              # Expo config
```

### 6.2 Key Features

**Authentication:**
- Login/Register screens
- Email verification
- Password reset
- Biometric authentication (Face ID/Touch ID)
- Secure token storage

**Dashboard:**
- Device list with status indicators
- Quick actions (add device, install app)
- Recent activity
- Usage statistics

**Device Management:**
- Device list view
- Device detail view
- Device settings
- Firmware generation (simplified)
- Device pairing via QR code

**App Management:**
- Browse app store
- Search and filter apps
- App detail view with preview
- Install/configure apps
- Manage installed apps
- Reorder apps (drag-and-drop)

**App Configuration:**
- Form-based config (generated from app schema)
- Live preview
- Save/cancel

**Notifications:**
- Push notifications
- In-app notification center
- Device alerts

**Settings:**
- Profile management
- Subscription management
- App settings
- About/Help

### 6.3 Mobile-Specific Features

1. **QR Code Scanning**
   - Device pairing
   - Quick app installation
   - Share device config

2. **Push Notifications**
   - Device offline/online
   - App rendering failures
   - System updates

3. **Offline Support**
   - Cache device/app data
   - Queue actions when offline
   - Sync when online

4. **Camera Integration**
   - Take photos for custom apps
   - QR code scanning

5. **Location Services**
   - Auto-detect timezone
   - Location-based app suggestions

---

## Phase 7: Monitoring & Observability

### 7.1 Application Monitoring

**Required Changes:**

1. **Logging**
   - Structured logging (JSON)
   - Log levels (DEBUG, INFO, WARNING, ERROR)
   - Centralized logging (DO Logs or external service)
   - User ID in all logs (for debugging)

2. **Metrics**
   - Application metrics (Prometheus format)
   - Business metrics (signups, active users, API calls)
   - Performance metrics (response times, error rates)
   - Infrastructure metrics (CPU, memory, DB connections)

3. **Error Tracking**
   - Sentry integration
   - Error aggregation
   - User context in errors
   - Alerting on critical errors

4. **APM (Application Performance Monitoring)**
   - New Relic, Datadog, or similar
   - Database query monitoring
   - API endpoint performance
   - Slow query detection

### 7.2 Health Checks

**Required Changes:**

1. **Health Endpoint**
   - `/health` - Basic health check
   - `/health/detailed` - Database, Redis, storage connectivity
   - Used by App Platform for auto-scaling

2. **Uptime Monitoring**
   - External monitoring (UptimeRobot, Pingdom)
   - Alert on downtime

---

## Phase 8: DevOps & CI/CD

### 8.1 CI/CD Pipeline

**Required Changes:**

1. **GitHub Actions Workflow**
   ```yaml
   - Test suite on PR
   - Build Docker image
   - Run migrations in test DB
   - Deploy to staging
   - Run E2E tests
   - Deploy to production (on main branch)
   ```

2. **Database Migrations**
   - Alembic for migration management
   - Automated migration on deploy
   - Rollback capability

3. **Environment Management**
   - Staging environment
   - Production environment
   - Feature flags for gradual rollouts

### 8.2 Backup & Disaster Recovery

**Required Changes:**

1. **Database Backups**
   - Automated daily backups (DO managed)
   - Point-in-time recovery
   - Backup retention policy

2. **Object Storage Backups**
   - Versioning enabled
   - Cross-region replication (optional)

3. **Disaster Recovery Plan**
   - Documented recovery procedures
   - Regular DR drills
   - RTO/RPO targets

---

## Phase 9: Compliance & Legal

### 9.1 GDPR Compliance

**Required Changes:**

1. **Data Export**
   - `GET /v1/me/data-export` - Export all user data

2. **Data Deletion**
   - `DELETE /v1/me` - Delete account and all data
   - Cascade delete all related data
   - Anonymize logs

3. **Privacy Policy**
   - Cookie consent
   - Data processing transparency

### 9.2 Terms of Service

1. **Acceptance Flow**
   - Require ToS acceptance on signup
   - Version tracking
   - Re-acceptance on updates

2. **Content Moderation**
   - User-uploaded app review (optional)
   - Abuse reporting

---

## Implementation Timeline

### Phase 1: Foundation (Weeks 1-4)
- Database migration to PostgreSQL
- File storage abstraction
- DigitalOcean App Platform setup
- Basic monitoring

### Phase 2: Multi-Tenancy (Weeks 5-6)
- Row-level security
- Enhanced authentication
- Email verification
- Password reset

### Phase 3: Billing (Weeks 7-9)
- Stripe integration
- Subscription management
- Plan enforcement
- Usage tracking

### Phase 4: UX Improvements (Weeks 10-12)
- Onboarding flow
- UI simplification
- App store interface
- Help system

### Phase 5: Mobile API (Weeks 13-14)
- Enhanced REST API
- JWT authentication
- WebSocket improvements

### Phase 6: Mobile App (Weeks 15-22)
- React Native app development
- Core features
- Testing
- App store submission

### Phase 7: Polish & Launch (Weeks 23-24)
- Bug fixes
- Performance optimization
- Documentation
- Marketing site

---

## Cost Estimates (Monthly)

**DigitalOcean App Platform:**
- App: $12-24/month (2 professional-xs instances)
- PostgreSQL: $15-60/month (depending on size)
- Redis: $15/month (basic plan)
- Spaces: ~$5-20/month (storage + bandwidth)
- **Total: ~$50-120/month** (before scaling)

**Third-Party Services:**
- Stripe: 2.9% + $0.30 per transaction
- Email service (SendGrid): $15-50/month
- Monitoring (Sentry): $26-80/month
- **Total: ~$40-130/month**

**Total Infrastructure: ~$90-250/month** (for initial launch)

---

## Risk Mitigation

1. **Data Migration Risk**
   - Thorough testing of migration script
   - Backup before migration
   - Rollback plan

2. **Performance Risk**
   - Load testing before launch
   - Auto-scaling configuration
   - Database connection pooling

3. **Security Risk**
   - Security audit
   - Penetration testing
   - Regular security updates

4. **User Adoption Risk**
   - Beta testing program
   - User feedback loops
   - Iterative improvements

---

## Success Metrics

- **User Acquisition**: Signups per month
- **Activation**: % of users who add first device
- **Retention**: Monthly active users
- **Revenue**: MRR (Monthly Recurring Revenue)
- **Churn**: Monthly churn rate
- **NPS**: Net Promoter Score
- **API Usage**: API calls per user
- **Support Tickets**: Tickets per user

---

## Next Steps

1. Review and approve this plan
2. Set up DigitalOcean account and App Platform
3. Create staging environment
4. Begin Phase 1 implementation
5. Establish beta testing program
6. Plan marketing and launch strategy
