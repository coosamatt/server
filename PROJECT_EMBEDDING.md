# Tronbyt Server - Project Overview

## Project Purpose

Tronbyt Server is a FastAPI-based web application for managing apps on Tronbyt devices (flashed Tidbyt devices). It provides a local, self-hosted alternative to Tidbyt's cloud services, allowing users to:

- Manage apps completely locally without cloud dependencies
- Use a web UI for better app discoverability
- Support custom hardware (64x32 matrix LED displays)
- Run community apps that may be blocked by Tidbyt's servers
- Generate and flash custom firmware for devices

## Technology Stack

- **Framework**: FastAPI (Python web framework)
- **Database**: SQLite (stored in `users/usersdb.sqlite`)
- **Templates**: Jinja2 with FastAPI-Babel for i18n
- **Authentication**: FastAPI-Login with session-based auth
- **App Rendering**: Pixlet C library (via ctypes) - renders `.star` files to WebP images
- **Caching**: In-memory by default, Redis optional
- **Synchronization**: Multiprocessing or Redis-based sync for device notifications
- **Package Management**: PDM (Python Dependency Manager)
- **Type Checking**: MyPy (strict mode)
- **Linting**: Ruff
- **Testing**: Pytest

## Project Structure

```
tronbyt_server/
├── main.py              # FastAPI app entry point, lifespan management
├── config.py            # Settings management (Pydantic Settings)
├── db.py                # Database operations, migrations, user/device/app management
├── dependencies.py      # FastAPI dependencies (auth, DB connections)
├── pixlet.py            # Pixlet C library wrapper
├── sync.py              # Synchronization primitives (multiprocessing/Redis)
├── utils.py             # Utility functions (rendering, git operations)
├── system_apps.py       # System apps repository management
├── firmware_utils.py    # Firmware generation utilities
├── flash.py             # Firmware flashing utilities
├── templates.py         # Jinja2 template environment
├── models/              # Pydantic data models
│   ├── user.py         # User model
│   ├── device.py       # Device model
│   └── app.py          # App model
└── routers/             # FastAPI route handlers
    ├── api.py          # REST API endpoints (/v0/*)
    ├── auth.py         # Authentication routes
    ├── manager.py      # Web UI management routes
    └── websockets.py   # WebSocket endpoints
```

## Core Data Models

### User Model
- `username`: Alphanumeric with underscores/hyphens
- `password`: Hashed password (Werkzeug)
- `email`: Optional email
- `devices`: Dict of Device objects keyed by device ID
- `api_key`: 32-character API key for REST API access
- `theme_preference`: "light", "dark", or "system"
- `system_repo_url`: Git repo URL for system apps
- `app_repo_url`: Git repo URL for user apps

### Device Model
- `id`: 8-character hex device ID (DeviceID type)
- `name`: Display name
- `type`: Device type (tidbyt_gen1, tidbyt_gen2, tronbyt_s3, tronbyt_s3_wide, raspberrypi, pixoticker, other)
- `api_key`: Device-specific API key
- `img_url`: Image URL endpoint
- `ws_url`: WebSocket URL
- `brightness`: 0-100 percentage (stored as percentage, converted to 8-bit for firmware)
- `night_mode_enabled`: Boolean
- `night_mode_app`: Installation ID of night mode app
- `night_start`/`night_end`: HH:MM format time strings
- `night_brightness`: 0-100 percentage
- `dim_time`: Optional dimming start time (HH:MM)
- `dim_brightness`: Optional dim brightness (0-100)
- `default_interval`: Default app interval in minutes
- `timezone`: Optional timezone string
- `location`: Location object (lat/lng, timezone, locality)
- `apps`: Dict of App objects keyed by installation ID (iname)
- `last_app_index`: Last displayed app index
- `pinned_app`: Installation ID of pinned app (always shown first)

### App Model
- `iname`: Installation ID (unique identifier for this app instance)
- `name`: App name (e.g., "clock", "weather")
- `uinterval`: Update interval in minutes
- `display_time`: Display duration in seconds (0 = use device default)
- `enabled`: Whether app is active
- `pushed`: Whether app was pushed via API
- `order`: Display order
- `last_render`: Timestamp of last render
- `path`: Path to `.star` file
- `start_time`/`end_time`: Optional time range (time objects)
- `days`: Legacy list of active weekdays
- `use_custom_recurrence`: Flag to use new recurrence system
- `recurrence_type`: "daily", "weekly", "monthly", "yearly"
- `recurrence_interval`: Every X days/weeks/months/years
- `recurrence_pattern`: RecurrencePattern object (day_of_month, day_of_week, weekdays)
- `recurrence_start_date`/`recurrence_end_date`: Date range
- `config`: App configuration dict
- `empty_last_render`: Flag if last render was empty
- `render_messages`: List of messages from Pixlet rendering

## Database Schema

### Tables
- `json_data`: Stores user data as JSON
  - `id`: INTEGER PRIMARY KEY
  - `username`: TEXT UNIQUE
  - `data`: TEXT (JSON serialized User object)
- `meta`: Stores schema version
  - `schema_version`: INTEGER

### Schema Migrations
Current schema version: **4**

Migration history:
- **v0 → v1**: Migrate app configs from files to JSON, populate app paths, migrate brightness to percentage
- **v1 → v2**: Generate API keys for users
- **v2 → v3**: Migrate location.name to location.locality
- **v3 → v4**: Migrate recurrence_pattern from list to dict

Database backups are created automatically on startup in production mode (stored in `users/backups/`).

## Key Workflows

### App Rendering Flow
1. Device requests next app via `/next` endpoint
2. Server determines which app should be displayed based on:
   - Pinned app (always first)
   - Schedule (time range, recurrence pattern)
   - Enabled status
   - Last render time vs update interval
3. If app needs rendering:
   - Load `.star` file from path
   - Merge app config with device defaults (`$tz`, `$2x`)
   - Call Pixlet C library to render to WebP
   - Save WebP to `data/webp/{device_id}/{app_name}-{iname}.webp`
   - Store render messages in app model
4. Return WebP image with headers:
   - `Tronbyt-Dwell-Secs`: Display duration
   - `Tronbyt-Brightness`: Brightness percentage (0-100)

### Device Polling
- Devices poll `/next` endpoint periodically
- Server uses long-polling with synchronization primitives
- When new image is pushed or app updated, sync manager notifies waiting requests
- Supports multiprocessing (default) or Redis-based sync

### Brightness Management
- Stored as percentage (0-100) in database
- Priority: night mode > dim mode > normal brightness
- Converted to 8-bit (0-255) for firmware API compatibility
- UI uses 0-5 scale for legacy compatibility (mapped to percentages)

### Night Mode & Dim Mode
- **Night Mode**: Full night mode with optional night app, brightness, and time range
- **Dim Mode**: Dimming without full night mode (uses dim_time and dim_brightness)
- Both support wrapped time ranges (e.g., 22:00 to 06:00)
- Timezone-aware using device timezone or location timezone

### App Scheduling
Two scheduling systems:
1. **Legacy**: Simple day-of-week list with time range
2. **Custom Recurrence**: Advanced patterns
   - Daily: Every X days
   - Weekly: Every X weeks on specific weekdays
   - Monthly: Every X months on day of month or weekday pattern (e.g., "first_monday")
   - Yearly: Every X years on same month/day

### Firmware Generation
- Users can generate custom firmware with WiFi credentials
- Firmware includes server URL for image polling
- Supports multiple device types with different hardware configurations

## API Endpoints

### REST API (`/v0/*`)
All endpoints require API key authentication via `Authorization: Bearer {api_key}` header.

**Device Management:**
- `GET /v0/devices` - List all devices for user
- `GET /v0/devices/{device_id}` - Get device details
- `PATCH /v0/devices/{device_id}` - Update device settings

**App Management:**
- `GET /v0/devices/{device_id}/installations` - List apps on device
- `GET /v0/devices/{device_id}/installations/{installation_id}` - Get app details
- `PATCH /v0/devices/{device_id}/installations/{installation_id}` - Update app settings
- `DELETE /v0/devices/{device_id}/installations/{installation_id}` - Delete pushed app

**Image Pushing:**
- `POST /v0/devices/{device_id}/push` - Push WebP image (base64 encoded)
- `POST /v0/devices/{device_id}/push_app` - Push app with config (renders and pushes)

**Utilities:**
- `GET /v0/dots` - Generate dots SVG mask pattern

### Device Endpoints
- `GET /{device_id}/next` - Get next app image (long-polling)
- `GET /{device_id}/currentapp` - Get current app info
- `GET /{device_id}/webp/{filename}` - Serve WebP images

### Web UI Routes (`/manager/*`)
- Device management, app configuration, firmware generation
- Uses Jinja2 templates with Babel i18n support
- Session-based authentication

## Configuration

### Environment Variables
- `SECRET_KEY`: Session secret key
- `USERS_DIR`: Directory for user data (default: "users")
- `DATA_DIR`: Directory for app data (default: "data")
- `PRODUCTION`: "1" for production mode (enables backups)
- `DB_FILE`: SQLite database path (default: "users/usersdb.sqlite")
- `LANGUAGES`: Supported languages (default: ["en", "de"])
- `MAX_USERS`: Maximum number of users (default: 100)
- `ENABLE_USER_REGISTRATION`: "1" to allow open registration
- `LOG_LEVEL`: Logging level (default: "WARNING")
- `SYSTEM_APPS_REPO`: Git repo URL for system apps
- `LIBPIXLET_PATH`: Override path to libpixlet.so/dylib
- `REDIS_URL`: Redis connection string (optional, for caching/sync)

### Directory Structure
```
users/
├── usersdb.sqlite          # SQLite database
├── backups/                # Database backups
└── {username}/             # Per-user directories
    └── apps/               # User-uploaded apps

data/
├── system-apps/            # Cloned system apps repo
├── system-apps.json        # Generated app list
├── webp/                   # Rendered WebP images
│   └── {device_id}/
│       ├── {app}-{iname}.webp
│       └── pushed/         # Pushed images
├── apps/                   # App preview images
└── firmware/               # Firmware files
```

## Security Considerations

- Path traversal protection using `secure_filename()` and path validation
- API key authentication for REST endpoints
- Session-based authentication for web UI
- SQL injection protection via parameterized queries
- Password hashing with Werkzeug
- Device ID validation (8-char hex pattern)

## Development Patterns

### Database Access
- Use `get_db()` dependency for database connections
- Always use context managers (`with db_conn:`)
- User data stored as JSON in `json_data` table
- Load/save via Pydantic models (User, Device, App)

### Error Handling
- Use FastAPI HTTPException for API errors
- Logging via Python logging module
- Graceful degradation (e.g., fallback timezones)

### Rendering
- Pixlet C library called via ctypes
- Supports 1x (64x32) and 2x (128x64) rendering
- WebP format for images
- Config merged with device defaults before rendering

### Synchronization
- Multiprocessing sync manager (default) for single-instance deployments
- Redis sync manager for multi-instance deployments
- Long-polling with timeout for device requests
- Notify mechanism when new images available

## Testing

Test files in `tests/` directory:
- `test_api.py` - API endpoint tests
- `test_devices_api.py` - Device API tests
- `test_app_create_edit_delete.py` - App management tests
- `test_websockets.py` - WebSocket tests
- `test_schedule.py` - Scheduling logic tests
- `test_user_registration.py` - User registration tests
- `test_files_upload+delete.py` - File operation tests
- `test_dots_svg.py` - Dots SVG generation tests

Run tests: `pdm test` or `pytest`

## Key Dependencies

- `fastapi>=0.117.1` - Web framework
- `uvicorn[standard]>=0.36.0` - ASGI server
- `pydantic-settings>=2.10.1` - Settings management
- `fastapi-babel>=1.0.0` - i18n support
- `fastapi-login>=1.10.3` - Authentication
- `Jinja2>=3.1.6` - Template engine
- `werkzeug>=3.1.3` - Password hashing, utilities
- `redis>=6.4.0` - Optional Redis support
- `httpx>=0.28.1` - HTTP client
- `esptool` - ESP32 firmware flashing
- `requests` - HTTP requests
- `tzlocal` - Local timezone detection
- `python-multipart` - Form data handling

## Deployment

### Docker
- Default compose file: `docker-compose.yaml`
- Dev compose: `docker-compose.dev.yaml`
- HTTPS with Caddy: `docker-compose.https.yaml`
- Redis support: `docker-compose.redis.yaml`

### Native Installation
- Homebrew formula available
- Run with: `pdm run ./run`
- Development: `pdm install` then `pdm run ./run`

### Render.com
- `render.yaml` for Render deployment
- Default admin password: "pezzward"
- Health check endpoint available

## Important Notes

1. **Data Storage**: User data stored as JSON in SQLite - allows flexible schema evolution
2. **App Paths**: Can be system apps (`system-apps/apps/{name}/{name}.star`) or user apps (`users/{username}/apps/{name}/{name}.star`)
3. **2x Support**: Only `tronbyt_s3_wide` supports 2x apps (128x64). Apps must declare `supports2x: true` in manifest.
4. **Pinned Apps**: Pinned apps always display first, regardless of schedule
5. **Empty Renders**: Apps that render empty images are marked with `empty_last_render` flag
6. **Render Messages**: Pixlet can return messages during rendering (warnings, errors) - stored in app model
7. **Time Formats**: Times stored as HH:MM strings, with legacy integer (hour-only) support
8. **Brightness**: Stored as percentage but converted to 8-bit for API compatibility
9. **Timezone Handling**: Device timezone from location or explicit timezone setting, falls back to local timezone
10. **Git Operations**: System apps and user repos cloned/updated via git commands

## Common Development Tasks

### Adding a New Device Type
1. Add to `DeviceType` literal in `models/device.py`
2. Update `supports_2x()` method if needed
3. Update firmware generation if needed

### Adding a New API Endpoint
1. Add route to `routers/api.py`
2. Use `get_user_and_device_from_api_key` dependency for auth
3. Return appropriate Pydantic models or dicts

### Adding a Database Migration
1. Increment `get_current_schema_version()` in `db.py`
2. Add migration function (e.g., `migrate_new_feature()`)
3. Add migration call in `init_db()` with version check

### Adding a New App Field
1. Add field to `App` model in `models/app.py`
2. Update any serialization/deserialization logic
3. Update UI templates if needed
4. Consider migration if changing existing data structure

### Debugging Rendering Issues
- Check `app.render_messages` for Pixlet warnings/errors
- Verify app path exists and is readable
- Check config merging (device defaults added)
- Verify timezone and 2x support settings
