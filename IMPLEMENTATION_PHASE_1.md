# Phase 1 Implementation: Infrastructure & Database Migration

## Overview
This phase migrates from SQLite to PostgreSQL and local filesystem to object storage, setting the foundation for a scalable SaaS platform.

---

## 1.1 Database Migration: SQLite → PostgreSQL

### Tech Stack Decisions Needed
- **ORM**: We'll use SQLAlchemy (Python) to maintain compatibility with existing FastAPI codebase
- **Connection Pooling**: SQLAlchemy's built-in connection pooling
- **Migration Tool**: Alembic (SQLAlchemy's migration tool)

### Step 1: Add Dependencies

**File: `pyproject.toml`**
```toml
dependencies = [
    # ... existing dependencies ...
    "sqlalchemy>=2.0.0",
    "alembic>=1.13.0",
    "psycopg2-binary>=2.9.9",  # PostgreSQL adapter
    "asyncpg>=0.29.0",  # Optional: for async operations
]
```

**Action**: Run `pdm install` to install new dependencies

### Step 2: Create Database Abstraction Layer

**File: `tronbyt_server/db/base.py`**
```python
"""Base database interface for abstraction."""
from abc import ABC, abstractmethod
from typing import Any

class DatabaseInterface(ABC):
    """Abstract interface for database operations."""
    
    @abstractmethod
    def get_user(self, username: str) -> Any:
        """Get a user by username."""
        pass
    
    @abstractmethod
    def save_user(self, user: Any) -> bool:
        """Save a user."""
        pass
    
    @abstractmethod
    def get_all_users(self) -> list[Any]:
        """Get all users."""
        pass
    
    # Add other abstract methods as needed
```

**File: `tronbyt_server/db/postgres.py`**
```python
"""PostgreSQL database implementation using SQLAlchemy."""
import os
from contextlib import contextmanager
from typing import Generator
from uuid import uuid4

from sqlalchemy import create_engine, Column, String, Boolean, DateTime, Integer, JSON, ForeignKey, Text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.ext.declarative import declarative_base
from sqlalchemy.orm import sessionmaker, Session, relationship
from sqlalchemy.sql import func
from sqlalchemy.pool import QueuePool

from tronbyt_server.config import get_settings
from tronbyt_server.db.base import DatabaseInterface

Base = declarative_base()

# SQLAlchemy Models
class UserModel(Base):
    """SQLAlchemy model for users table."""
    __tablename__ = "users"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid4)
    username = Column(String(255), unique=True, nullable=False, index=True)
    email = Column(String(255), unique=True, nullable=False, index=True)
    password_hash = Column(String(255), nullable=False)
    api_key = Column(String(32), unique=True, nullable=False, index=True)
    theme_preference = Column(String(10), default="system")
    subscription_plan = Column(String(50), default="free")
    subscription_status = Column(String(50), default="active")
    phone_number = Column(String(20), nullable=True, index=True)  # For SMS auth
    phone_verified = Column(Boolean, default=False)
    onboarding_completed = Column(Boolean, default=False)
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    updated_at = Column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now())
    
    # Relationships
    devices = relationship("DeviceModel", back_populates="user", cascade="all, delete-orphan")


class DeviceModel(Base):
    """SQLAlchemy model for devices table."""
    __tablename__ = "devices"
    
    id = Column(String(8), primary_key=True)
    user_id = Column(UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    name = Column(String(255), default="")
    type = Column(String(50), default="tidbyt_gen1")
    api_key = Column(String(32), unique=True, nullable=False)
    img_url = Column(String(255), default="")
    ws_url = Column(String(255), default="")
    notes = Column(Text, default="")
    brightness = Column(Integer, default=100)
    night_mode_enabled = Column(Boolean, default=False)
    night_mode_app = Column(String(255), default="")
    night_start = Column(String(10), nullable=True)
    night_end = Column(String(10), nullable=True)
    night_brightness = Column(Integer, default=0)
    dim_time = Column(String(10), nullable=True)
    dim_brightness = Column(Integer, nullable=True)
    default_interval = Column(Integer, default=15)
    timezone = Column(String(100), nullable=True)
    location_lat = Column(String(50), nullable=True)
    location_lng = Column(String(50), nullable=True)
    location_locality = Column(String(255), default="")
    location_description = Column(String(255), default="")
    location_place_id = Column(String(255), default="")
    location_timezone = Column(String(100), nullable=True)
    last_app_index = Column(Integer, default=0)
    pinned_app = Column(String(255), nullable=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    updated_at = Column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now())
    
    # Relationships
    user = relationship("UserModel", back_populates="devices")
    apps = relationship("AppModel", back_populates="device", cascade="all, delete-orphan")


class AppModel(Base):
    """SQLAlchemy model for apps table."""
    __tablename__ = "apps"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid4)
    device_id = Column(String(8), ForeignKey("devices.id", ondelete="CASCADE"), nullable=False, index=True)
    iname = Column(String(255), nullable=False)  # Installation name
    name = Column(String(255), nullable=False)  # App name
    uinterval = Column(Integer, default=0)
    display_time = Column(Integer, default=0)
    notes = Column(Text, default="")
    enabled = Column(Boolean, default=True)
    pushed = Column(Boolean, default=False)
    order = Column(Integer, default=0)
    last_render = Column(Integer, default=0)
    path = Column(String(500), nullable=True)
    start_time = Column(String(10), nullable=True)
    end_time = Column(String(10), nullable=True)
    days = Column(JSON, default=list)  # Legacy days list
    use_custom_recurrence = Column(Boolean, default=False)
    recurrence_type = Column(String(20), default="daily")
    recurrence_interval = Column(Integer, default=1)
    recurrence_pattern = Column(JSON, default=dict)
    recurrence_start_date = Column(String(10), nullable=True)
    recurrence_end_date = Column(String(10), nullable=True)
    config = Column(JSON, default=dict)
    empty_last_render = Column(Boolean, default=False)
    render_messages = Column(JSON, default=list)
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    updated_at = Column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now())
    
    # Relationships
    device = relationship("DeviceModel", back_populates="apps")
    
    __table_args__ = (
        {"postgresql_partition_by": "device_id"},  # Optional: for partitioning
    )


class PostgresDatabase(DatabaseInterface):
    """PostgreSQL implementation of database interface."""
    
    def __init__(self):
        settings = get_settings()
        database_url = os.getenv("DATABASE_URL")
        if not database_url:
            raise ValueError("DATABASE_URL environment variable is required")
        
        # Create engine with connection pooling
        self.engine = create_engine(
            database_url,
            poolclass=QueuePool,
            pool_size=10,
            max_overflow=20,
            pool_pre_ping=True,  # Verify connections before using
            echo=False,  # Set to True for SQL debugging
        )
        
        # Create session factory
        self.SessionLocal = sessionmaker(
            bind=self.engine,
            autocommit=False,
            autoflush=False,
        )
    
    @contextmanager
    def get_session(self) -> Generator[Session, None, None]:
        """Get a database session with automatic cleanup."""
        session = self.SessionLocal()
        try:
            yield session
            session.commit()
        except Exception:
            session.rollback()
            raise
        finally:
            session.close()
    
    def get_user(self, username: str):
        """Get a user by username."""
        with self.get_session() as session:
            user_model = session.query(UserModel).filter(
                UserModel.username == username
            ).first()
            if user_model:
                return self._model_to_user(user_model)
            return None
    
    def _model_to_user(self, user_model: UserModel):
        """Convert SQLAlchemy model to User Pydantic model."""
        from tronbyt_server.models import User, Device
        
        # Get devices for this user
        devices = {}
        for device_model in user_model.devices:
            apps = {}
            for app_model in device_model.apps:
                from tronbyt_server.models import App
                app = App(
                    iname=app_model.iname,
                    name=app_model.name,
                    uinterval=app_model.uinterval,
                    display_time=app_model.display_time,
                    notes=app_model.notes,
                    enabled=app_model.enabled,
                    pushed=app_model.pushed,
                    order=app_model.order,
                    last_render=app_model.last_render,
                    path=app_model.path,
                    start_time=app_model.start_time,
                    end_time=app_model.end_time,
                    days=app_model.days or [],
                    use_custom_recurrence=app_model.use_custom_recurrence,
                    recurrence_type=app_model.recurrence_type,
                    recurrence_interval=app_model.recurrence_interval,
                    recurrence_pattern=app_model.recurrence_pattern or {},
                    recurrence_start_date=app_model.recurrence_start_date,
                    recurrence_end_date=app_model.recurrence_end_date,
                    config=app_model.config or {},
                    empty_last_render=app_model.empty_last_render,
                    render_messages=app_model.render_messages or [],
                )
                apps[app_model.iname] = app
            
            # Build location if exists
            location = None
            if device_model.location_lat and device_model.location_lng:
                from tronbyt_server.models.device import Location
                location = Location(
                    lat=float(device_model.location_lat),
                    lng=float(device_model.location_lng),
                    locality=device_model.location_locality,
                    description=device_model.location_description,
                    place_id=device_model.location_place_id,
                    timezone=device_model.location_timezone,
                )
            
            device = Device(
                id=device_model.id,
                name=device_model.name,
                type=device_model.type,
                api_key=device_model.api_key,
                img_url=device_model.img_url,
                ws_url=device_model.ws_url,
                notes=device_model.notes,
                brightness=device_model.brightness,
                night_mode_enabled=device_model.night_mode_enabled,
                night_mode_app=device_model.night_mode_app,
                night_start=device_model.night_start,
                night_end=device_model.night_end,
                night_brightness=device_model.night_brightness,
                dim_time=device_model.dim_time,
                dim_brightness=device_model.dim_brightness,
                default_interval=device_model.default_interval,
                timezone=device_model.timezone,
                location=location,
                apps=apps,
                last_app_index=device_model.last_app_index,
                pinned_app=device_model.pinned_app,
            )
            devices[device_model.id] = device
        
        return User(
            username=user_model.username,
            password=user_model.password_hash,
            email=user_model.email,
            devices=devices,
            api_key=user_model.api_key,
            theme_preference=user_model.theme_preference,
        )
    
    def save_user(self, user) -> bool:
        """Save a user to the database."""
        from tronbyt_server.models import User, Device, App
        
        try:
            with self.get_session() as session:
                # Get or create user model
                user_model = session.query(UserModel).filter(
                    UserModel.username == user.username
                ).first()
                
                if not user_model:
                    user_model = UserModel(
                        username=user.username,
                        email=getattr(user, 'email', ''),
                        password_hash=user.password,
                        api_key=user.api_key,
                        theme_preference=getattr(user, 'theme_preference', 'system'),
                    )
                    session.add(user_model)
                    session.flush()  # Get the ID
                else:
                    user_model.email = getattr(user, 'email', user_model.email)
                    user_model.password_hash = user.password
                    user_model.api_key = user.api_key
                    user_model.theme_preference = getattr(user, 'theme_preference', user_model.theme_preference)
                
                # Handle devices
                existing_device_ids = {d.id for d in user_model.devices}
                current_device_ids = set(user.devices.keys())
                
                # Delete removed devices
                for device_id in existing_device_ids - current_device_ids:
                    device_model = session.query(DeviceModel).filter(
                        DeviceModel.id == device_id
                    ).first()
                    if device_model:
                        session.delete(device_model)
                
                # Update or create devices
                for device_id, device in user.devices.items():
                    device_model = session.query(DeviceModel).filter(
                        DeviceModel.id == device_id
                    ).first()
                    
                    if not device_model:
                        device_model = DeviceModel(
                            id=device.id,
                            user_id=user_model.id,
                            name=device.name,
                            type=device.type,
                            api_key=device.api_key,
                        )
                        session.add(device_model)
                    
                    # Update device fields
                    device_model.name = device.name
                    device_model.type = device.type
                    device_model.api_key = device.api_key
                    device_model.img_url = device.img_url
                    device_model.ws_url = device.ws_url
                    device_model.notes = device.notes
                    device_model.brightness = device.brightness
                    device_model.night_mode_enabled = device.night_mode_enabled
                    device_model.night_mode_app = device.night_mode_app
                    device_model.night_start = device.night_start
                    device_model.night_end = device.night_end
                    device_model.night_brightness = device.night_brightness
                    device_model.dim_time = device.dim_time
                    device_model.dim_brightness = device.dim_brightness
                    device_model.default_interval = device.default_interval
                    device_model.timezone = device.timezone
                    device_model.last_app_index = device.last_app_index
                    device_model.pinned_app = device.pinned_app
                    
                    # Handle location
                    if device.location:
                        device_model.location_lat = str(device.location.lat)
                        device_model.location_lng = str(device.location.lng)
                        device_model.location_locality = device.location.locality
                        device_model.location_description = device.location.description
                        device_model.location_place_id = device.location.place_id
                        device_model.location_timezone = device.location.timezone
                    
                    session.flush()  # Get device ID for apps
                    
                    # Handle apps
                    existing_app_inames = {a.iname for a in device_model.apps}
                    current_app_inames = set(device.apps.keys())
                    
                    # Delete removed apps
                    for iname in existing_app_inames - current_app_inames:
                        app_model = session.query(AppModel).filter(
                            AppModel.device_id == device_id,
                            AppModel.iname == iname
                        ).first()
                        if app_model:
                            session.delete(app_model)
                    
                    # Update or create apps
                    for iname, app in device.apps.items():
                        app_model = session.query(AppModel).filter(
                            AppModel.device_id == device_id,
                            AppModel.iname == iname
                        ).first()
                        
                        if not app_model:
                            app_model = AppModel(
                                device_id=device_id,
                                iname=app.iname,
                                name=app.name,
                            )
                            session.add(app_model)
                        
                        # Update app fields
                        app_model.uinterval = app.uinterval
                        app_model.display_time = app.display_time
                        app_model.notes = app.notes
                        app_model.enabled = app.enabled
                        app_model.pushed = app.pushed
                        app_model.order = app.order
                        app_model.last_render = app.last_render
                        app_model.path = app.path
                        app_model.start_time = app.start_time
                        app_model.end_time = app.end_time
                        app_model.days = app.days
                        app_model.use_custom_recurrence = app.use_custom_recurrence
                        app_model.recurrence_type = app.recurrence_type
                        app_model.recurrence_interval = app.recurrence_interval
                        app_model.recurrence_pattern = app.recurrence_pattern
                        app_model.recurrence_start_date = app.recurrence_start_date
                        app_model.recurrence_end_date = app.recurrence_end_date
                        app_model.config = app.config
                        app_model.empty_last_render = app.empty_last_render
                        app_model.render_messages = app.render_messages
                
                return True
        except Exception as e:
            import logging
            logging.error(f"Error saving user: {e}")
            return False
    
    def get_all_users(self):
        """Get all users from the database."""
        users = []
        with self.get_session() as session:
            user_models = session.query(UserModel).all()
            for user_model in user_models:
                users.append(self._model_to_user(user_model))
        return users
    
    def has_users(self) -> bool:
        """Check if any users exist."""
        with self.get_session() as session:
            count = session.query(UserModel).count()
            return count > 0
    
    def init_db(self):
        """Initialize database tables."""
        Base.metadata.create_all(bind=self.engine)
```

### Step 3: Create Alembic Migration Setup

**File: `alembic.ini`** (create in project root)
```ini
[alembic]
script_location = alembic
prepend_sys_path = .
version_path_separator = os

[loggers]
keys = root,sqlalchemy,alembic

[handlers]
keys = console

[formatters]
keys = generic

[logger_root]
level = WARN
handlers = console
qualname =

[logger_sqlalchemy]
level = WARN
handlers =
qualname = sqlalchemy.engine

[logger_alembic]
level = INFO
handlers =
qualname = alembic

[handler_console]
class = StreamHandler
args = (sys.stderr,)
level = NOTSET
formatter = generic

[formatter_generic]
format = %(levelname)-5.5s [%(name)s] %(message)s
datefmt = %H:%M:%S
```

**File: `alembic/env.py`** (create `alembic/` directory first)
```python
"""Alembic environment configuration."""
from logging.config import fileConfig
import os
import sys

from sqlalchemy import engine_from_config
from sqlalchemy import pool

from alembic import context

# Add project root to path
sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

# Import your models
from tronbyt_server.db.postgres import Base, UserModel, DeviceModel, AppModel
from tronbyt_server.config import get_settings

# this is the Alembic Config object
config = context.config

# Interpret the config file for Python logging
if config.config_file_name is not None:
    fileConfig(config.config_file_name)

# Get database URL from environment
settings = get_settings()
database_url = os.getenv("DATABASE_URL")
if database_url:
    config.set_main_option("sqlalchemy.url", database_url)

# Set target metadata
target_metadata = Base.metadata

def run_migrations_offline() -> None:
    """Run migrations in 'offline' mode."""
    url = config.get_main_option("sqlalchemy.url")
    context.configure(
        url=url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
    )

    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    """Run migrations in 'online' mode."""
    connectable = engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )

    with connectable.connect() as connection:
        context.configure(
            connection=connection, target_metadata=target_metadata
        )

        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
```

**File: `alembic/script.py.mako`** (template for migrations)
```python
"""${message}

Revision ID: ${up_revision}
Revises: ${down_revision | comma,n}
Create Date: ${create_date}

"""
from alembic import op
import sqlalchemy as sa
${imports if imports else ""}

# revision identifiers, used by Alembic.
revision = ${repr(up_revision)}
down_revision = ${repr(down_revision)}
branch_labels = ${repr(branch_labels)}
depends_on = ${repr(depends_on)}


def upgrade() -> None:
    ${upgrades if upgrades else "pass"}


def downgrade() -> None:
    ${downgrades if downgrades else "pass"}
```

### Step 4: Create Initial Migration

**Action**: Run these commands:
```bash
# Initialize Alembic (if not already done)
alembic init alembic

# Create initial migration
alembic revision --autogenerate -m "Initial schema: users, devices, apps"

# Review the generated migration file in alembic/versions/
# Then apply it:
alembic upgrade head
```

### Step 5: Update Config to Support Both Databases

**File: `tronbyt_server/config.py`** (add to Settings class)
```python
class Settings(BaseSettings):
    # ... existing settings ...
    
    # Database configuration
    DATABASE_URL: str | None = None  # PostgreSQL connection string
    USE_POSTGRES: str = "0"  # "1" to use PostgreSQL, "0" for SQLite (legacy)
    
    # ... rest of settings ...
```

### Step 6: Update db.py to Use Database Abstraction

**File: `tronbyt_server/db.py`** (add at top)
```python
"""Database utility functions for Tronbyt Server."""

import os
from tronbyt_server.config import get_settings

# Determine which database to use
_settings = get_settings()
if _settings.USE_POSTGRES == "1" and _settings.DATABASE_URL:
    from tronbyt_server.db.postgres import PostgresDatabase
    _db_instance = PostgresDatabase()
else:
    # Fall back to SQLite implementation
    from tronbyt_server.db.sqlite import SQLiteDatabase  # You'll need to create this wrapper
    _db_instance = SQLiteDatabase()

# Export database functions that delegate to the appropriate implementation
def get_db():
    """Get database connection (legacy compatibility)."""
    return _db_instance.get_db()

def get_user(username: str):
    """Get a user by username."""
    return _db_instance.get_user(username)

# ... wrap other functions similarly ...
```

### Step 7: Create Migration Script from SQLite to PostgreSQL

**File: `scripts/migrate_sqlite_to_postgres.py`**
```python
"""Migration script to move data from SQLite to PostgreSQL."""
import json
import logging
import sqlite3
from pathlib import Path

from tronbyt_server.config import get_settings
from tronbyt_server.db.postgres import PostgresDatabase, UserModel, DeviceModel, AppModel
from tronbyt_server.models import User

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)


def migrate_sqlite_to_postgres():
    """Migrate all data from SQLite to PostgreSQL."""
    settings = get_settings()
    
    # Connect to SQLite
    sqlite_conn = sqlite3.connect(settings.DB_FILE)
    sqlite_cursor = sqlite_conn.cursor()
    
    # Initialize PostgreSQL
    postgres_db = PostgresDatabase()
    postgres_db.init_db()  # Create tables if they don't exist
    
    # Get all users from SQLite
    sqlite_cursor.execute("SELECT username, data FROM json_data")
    rows = sqlite_cursor.fetchall()
    
    logger.info(f"Found {len(rows)} users to migrate")
    
    for username, data_json in rows:
        try:
            logger.info(f"Migrating user: {username}")
            user_data = json.loads(data_json)
            user = User(**user_data)
            
            # Save to PostgreSQL
            if postgres_db.save_user(user):
                logger.info(f"Successfully migrated user: {username}")
            else:
                logger.error(f"Failed to migrate user: {username}")
        except Exception as e:
            logger.error(f"Error migrating user {username}: {e}")
    
    sqlite_conn.close()
    logger.info("Migration complete!")


if __name__ == "__main__":
    migrate_sqlite_to_postgres()
```

### Step 8: Update Main Application

**File: `tronbyt_server/main.py`** (update lifespan)
```python
@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncGenerator[None, None]:
    """Run startup and shutdown events."""
    # Startup
    logging.basicConfig(level=get_settings().LOG_LEVEL)
    logger = logging.getLogger(__name__)
    
    settings = get_settings()
    
    # Initialize database
    if settings.USE_POSTGRES == "1" and settings.DATABASE_URL:
        from tronbyt_server.db.postgres import PostgresDatabase
        postgres_db = PostgresDatabase()
        postgres_db.init_db()
        logger.info("PostgreSQL database initialized")
    else:
        # Legacy SQLite initialization
        db_connection = next(get_db(settings=settings))
        with db_connection:
            db.init_db(db_connection)
        logger.info("SQLite database initialized")
    
    yield
    
    # Shutdown
    from tronbyt_server.sync import get_sync_manager
    get_sync_manager(logger).shutdown()
```

---

## 1.2 File Storage Migration: Local Filesystem → Object Storage

### Tech Stack Decision
- **Storage**: DigitalOcean Spaces (S3-compatible)
- **SDK**: `boto3` for Python

### Step 1: Add Dependencies

**File: `pyproject.toml`**
```toml
dependencies = [
    # ... existing ...
    "boto3>=1.34.0",
]
```

### Step 2: Create Storage Abstraction

**File: `tronbyt_server/storage/__init__.py`**
```python
"""Storage abstraction module."""
from tronbyt_server.storage.base import StorageInterface
from tronbyt_server.storage.local import LocalStorage
from tronbyt_server.storage.spaces import SpacesStorage
from tronbyt_server.config import get_settings

def get_storage() -> StorageInterface:
    """Get the configured storage backend."""
    settings = get_settings()
    storage_type = os.getenv("STORAGE_TYPE", "local")
    
    if storage_type == "spaces":
        return SpacesStorage()
    else:
        return LocalStorage()
```

**File: `tronbyt_server/storage/base.py`**
```python
"""Base storage interface."""
from abc import ABC, abstractmethod
from pathlib import Path
from typing import BinaryIO


class StorageInterface(ABC):
    """Abstract interface for file storage."""
    
    @abstractmethod
    def write(self, path: str, data: bytes) -> bool:
        """Write data to storage."""
        pass
    
    @abstractmethod
    def read(self, path: str) -> bytes | None:
        """Read data from storage."""
        pass
    
    @abstractmethod
    def delete(self, path: str) -> bool:
        """Delete file from storage."""
        pass
    
    @abstractmethod
    def exists(self, path: str) -> bool:
        """Check if file exists."""
        pass
    
    @abstractmethod
    def get_url(self, path: str, expires_in: int = 3600) -> str:
        """Get URL for file (signed URL for private files)."""
        pass
    
    @abstractmethod
    def list_files(self, prefix: str) -> list[str]:
        """List files with given prefix."""
        pass
```

**File: `tronbyt_server/storage/local.py`**
```python
"""Local filesystem storage implementation."""
import os
from pathlib import Path
from typing import BinaryIO

from tronbyt_server.storage.base import StorageInterface
from tronbyt_server.config import get_settings


class LocalStorage(StorageInterface):
    """Local filesystem storage."""
    
    def __init__(self):
        settings = get_settings()
        self.base_path = Path(settings.DATA_DIR).absolute()
        self.base_path.mkdir(parents=True, exist_ok=True)
    
    def write(self, path: str, data: bytes) -> bool:
        """Write data to local filesystem."""
        try:
            file_path = self.base_path / path
            file_path.parent.mkdir(parents=True, exist_ok=True)
            file_path.write_bytes(data)
            return True
        except Exception as e:
            import logging
            logging.error(f"Error writing file {path}: {e}")
            return False
    
    def read(self, path: str) -> bytes | None:
        """Read data from local filesystem."""
        try:
            file_path = self.base_path / path
            if file_path.exists():
                return file_path.read_bytes()
            return None
        except Exception as e:
            import logging
            logging.error(f"Error reading file {path}: {e}")
            return None
    
    def delete(self, path: str) -> bool:
        """Delete file from local filesystem."""
        try:
            file_path = self.base_path / path
            if file_path.exists():
                file_path.unlink()
                return True
            return False
        except Exception as e:
            import logging
            logging.error(f"Error deleting file {path}: {e}")
            return False
    
    def exists(self, path: str) -> bool:
        """Check if file exists."""
        file_path = self.base_path / path
        return file_path.exists()
    
    def get_url(self, path: str, expires_in: int = 3600) -> str:
        """Get local file URL (for development)."""
        # In production, this would be served by the web server
        return f"/storage/{path}"
    
    def list_files(self, prefix: str) -> list[str]:
        """List files with given prefix."""
        prefix_path = self.base_path / prefix
        if not prefix_path.exists():
            return []
        
        files = []
        for file_path in prefix_path.rglob("*"):
            if file_path.is_file():
                relative_path = file_path.relative_to(self.base_path)
                files.append(str(relative_path))
        return files
```

**File: `tronbyt_server/storage/spaces.py`**
```python
"""DigitalOcean Spaces storage implementation."""
import os
from datetime import timedelta
from typing import BinaryIO

import boto3
from botocore.exceptions import ClientError

from tronbyt_server.storage.base import StorageInterface


class SpacesStorage(StorageInterface):
    """DigitalOcean Spaces (S3-compatible) storage."""
    
    def __init__(self):
        self.endpoint = os.getenv("SPACES_ENDPOINT")
        self.access_key = os.getenv("SPACES_KEY")
        self.secret_key = os.getenv("SPACES_SECRET")
        self.bucket = os.getenv("SPACES_BUCKET")
        self.region = os.getenv("SPACES_REGION", "nyc3")
        
        if not all([self.endpoint, self.access_key, self.secret_key, self.bucket]):
            raise ValueError("Spaces configuration incomplete. Check environment variables.")
        
        # Create S3 client
        self.s3_client = boto3.client(
            's3',
            endpoint_url=self.endpoint,
            aws_access_key_id=self.access_key,
            aws_secret_access_key=self.secret_key,
            region_name=self.region,
        )
    
    def write(self, path: str, data: bytes) -> bool:
        """Write data to Spaces."""
        try:
            self.s3_client.put_object(
                Bucket=self.bucket,
                Key=path,
                Body=data,
                ACL='private',  # Make private by default
            )
            return True
        except ClientError as e:
            import logging
            logging.error(f"Error writing to Spaces {path}: {e}")
            return False
    
    def read(self, path: str) -> bytes | None:
        """Read data from Spaces."""
        try:
            response = self.s3_client.get_object(
                Bucket=self.bucket,
                Key=path,
            )
            return response['Body'].read()
        except ClientError as e:
            if e.response['Error']['Code'] == 'NoSuchKey':
                return None
            import logging
            logging.error(f"Error reading from Spaces {path}: {e}")
            return None
    
    def delete(self, path: str) -> bool:
        """Delete file from Spaces."""
        try:
            self.s3_client.delete_object(
                Bucket=self.bucket,
                Key=path,
            )
            return True
        except ClientError as e:
            import logging
            logging.error(f"Error deleting from Spaces {path}: {e}")
            return False
    
    def exists(self, path: str) -> bool:
        """Check if file exists in Spaces."""
        try:
            self.s3_client.head_object(
                Bucket=self.bucket,
                Key=path,
            )
            return True
        except ClientError as e:
            if e.response['Error']['Code'] == '404':
                return False
            import logging
            logging.error(f"Error checking Spaces {path}: {e}")
            return False
    
    def get_url(self, path: str, expires_in: int = 3600) -> str:
        """Get signed URL for private file."""
        try:
            url = self.s3_client.generate_presigned_url(
                'get_object',
                Params={
                    'Bucket': self.bucket,
                    'Key': path,
                },
                ExpiresIn=expires_in,
            )
            return url
        except ClientError as e:
            import logging
            logging.error(f"Error generating signed URL for {path}: {e}")
            return ""
    
    def list_files(self, prefix: str) -> list[str]:
        """List files with given prefix."""
        try:
            response = self.s3_client.list_objects_v2(
                Bucket=self.bucket,
                Prefix=prefix,
            )
            if 'Contents' in response:
                return [obj['Key'] for obj in response['Contents']]
            return []
        except ClientError as e:
            import logging
            logging.error(f"Error listing files with prefix {prefix}: {e}")
            return []
```

### Step 3: Update File Operations to Use Storage Abstraction

**File: `tronbyt_server/db.py`** (update file operations)
```python
from tronbyt_server.storage import get_storage

def get_device_webp_dir(device_id: str, create: bool = True) -> str:
    """Get the WebP directory path for a device (returns path string, not Path object)."""
    return f"devices/{secure_filename(device_id)}/webp"

def save_webp_image(device_id: str, filename: str, image_data: bytes) -> bool:
    """Save a WebP image using storage abstraction."""
    storage = get_storage()
    path = f"{get_device_webp_dir(device_id)}/{filename}"
    return storage.write(path, image_data)

def get_webp_image(device_id: str, filename: str) -> bytes | None:
    """Get a WebP image using storage abstraction."""
    storage = get_storage()
    path = f"{get_device_webp_dir(device_id)}/{filename}"
    return storage.read(path)

def get_webp_url(device_id: str, filename: str, expires_in: int = 3600) -> str:
    """Get URL for a WebP image."""
    storage = get_storage()
    path = f"{get_device_webp_dir(device_id)}/{filename}"
    return storage.get_url(path, expires_in)
```

**File: `tronbyt_server/routers/api.py`** (update _push_image function)
```python
from tronbyt_server.storage import get_storage

def _push_image(
    device_id: str,
    installation_id: str | None,
    image_bytes: bytes,
    db_conn: sqlite3.Connection | None = None,
) -> None:
    """Push an image using storage abstraction."""
    storage = get_storage()
    
    if installation_id:
        filename = f"{secure_filename(installation_id)}.webp"
        path = f"devices/{device_id}/webp/pushed/{filename}"
    else:
        filename = f"__{time.monotonic_ns()}.webp"
        path = f"devices/{device_id}/webp/pushed/{filename}"
    
    if storage.write(path, image_bytes):
        logger.info(f"Pushed image to {path}")
        
        if installation_id and db_conn:
            db.add_pushed_app(db_conn, device_id, installation_id)
        
        push_new_image(device_id, logger)
    else:
        logger.error(f"Failed to push image to {path}")
```

### Step 4: Update Config

**File: `tronbyt_server/config.py`**
```python
class Settings(BaseSettings):
    # ... existing settings ...
    
    # Storage configuration
    STORAGE_TYPE: str = "local"  # "local" or "spaces"
    SPACES_ENDPOINT: str | None = None
    SPACES_KEY: str | None = None
    SPACES_SECRET: str | None = None
    SPACES_BUCKET: str | None = None
    SPACES_REGION: str = "nyc3"
```

---

## Next Steps

1. **Test Database Migration**: Run migration script on a copy of production data
2. **Test Storage Migration**: Verify file operations work with both local and Spaces
3. **Update Environment Variables**: Set `DATABASE_URL`, `USE_POSTGRES=1`, and Spaces credentials
4. **Deploy to Staging**: Test on DigitalOcean App Platform staging environment

## Questions for You

1. **SMS Provider**: Which service should we use? (Twilio, AWS SNS, Vonage, etc.)
2. **Next.js Setup**: Should we create a separate Next.js project or integrate it into this repo?
3. **Architecture**: Keep FastAPI as backend API + Next.js frontend, or migrate everything to Next.js?
