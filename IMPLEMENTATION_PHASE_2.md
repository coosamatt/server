# Phase 2 Implementation: Multi-Tenancy & Security Enhancements

## Overview
This phase implements proper tenant isolation, SMS-based authentication, enhanced security features, and rate limiting to prepare for a multi-tenant SaaS environment.

---

## 2.1 Tenant Isolation with Row-Level Security

### Step 1: Enable Row-Level Security in PostgreSQL

**File: `alembic/versions/XXXX_add_rls.py`** (create new migration)
```python
"""Add Row-Level Security policies."""
from alembic import op
import sqlalchemy as sa

revision = 'add_rls_policies'
down_revision = 'initial_schema'  # Update with your last revision
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Enable RLS on all tables
    op.execute("ALTER TABLE users ENABLE ROW LEVEL SECURITY")
    op.execute("ALTER TABLE devices ENABLE ROW LEVEL SECURITY")
    op.execute("ALTER TABLE apps ENABLE ROW LEVEL SECURITY")
    
    # Create policy function to get current user ID
    op.execute("""
        CREATE OR REPLACE FUNCTION current_user_id()
        RETURNS UUID AS $$
        BEGIN
            RETURN current_setting('app.current_user_id', true)::UUID;
        EXCEPTION
            WHEN OTHERS THEN
                RETURN NULL;
        END;
        $$ LANGUAGE plpgsql SECURITY DEFINER;
    """)
    
    # Users table: Users can only see/update themselves
    op.execute("""
        CREATE POLICY users_select_own ON users
            FOR SELECT
            USING (id = current_user_id());
    """)
    
    op.execute("""
        CREATE POLICY users_update_own ON users
            FOR UPDATE
            USING (id = current_user_id());
    """)
    
    # Admin can see all users (we'll handle this in application code)
    # For now, RLS allows users to only see themselves
    
    # Devices table: Users can only access their own devices
    op.execute("""
        CREATE POLICY devices_select_own ON devices
            FOR SELECT
            USING (user_id = current_user_id());
    """)
    
    op.execute("""
        CREATE POLICY devices_insert_own ON devices
            FOR INSERT
            WITH CHECK (user_id = current_user_id());
    """)
    
    op.execute("""
        CREATE POLICY devices_update_own ON devices
            FOR UPDATE
            USING (user_id = current_user_id());
    """)
    
    op.execute("""
        CREATE POLICY devices_delete_own ON devices
            FOR DELETE
            USING (user_id = current_user_id());
    """)
    
    # Apps table: Users can only access apps on their devices
    op.execute("""
        CREATE POLICY apps_select_own ON apps
            FOR SELECT
            USING (
                device_id IN (
                    SELECT id FROM devices WHERE user_id = current_user_id()
                )
            );
    """)
    
    op.execute("""
        CREATE POLICY apps_insert_own ON apps
            FOR INSERT
            WITH CHECK (
                device_id IN (
                    SELECT id FROM devices WHERE user_id = current_user_id()
                )
            );
    """)
    
    op.execute("""
        CREATE POLICY apps_update_own ON apps
            FOR UPDATE
            USING (
                device_id IN (
                    SELECT id FROM devices WHERE user_id = current_user_id()
                )
            );
    """)
    
    op.execute("""
        CREATE POLICY apps_delete_own ON apps
            FOR DELETE
            USING (
                device_id IN (
                    SELECT id FROM devices WHERE user_id = current_user_id()
                )
            );
    """)


def downgrade() -> None:
    # Drop policies
    op.execute("DROP POLICY IF EXISTS apps_delete_own ON apps")
    op.execute("DROP POLICY IF EXISTS apps_update_own ON apps")
    op.execute("DROP POLICY IF EXISTS apps_insert_own ON apps")
    op.execute("DROP POLICY IF EXISTS apps_select_own ON apps")
    
    op.execute("DROP POLICY IF EXISTS devices_delete_own ON devices")
    op.execute("DROP POLICY IF EXISTS devices_update_own ON devices")
    op.execute("DROP POLICY IF EXISTS devices_insert_own ON devices")
    op.execute("DROP POLICY IF EXISTS devices_select_own ON devices")
    
    op.execute("DROP POLICY IF EXISTS users_update_own ON users")
    op.execute("DROP POLICY IF EXISTS users_select_own ON users")
    
    # Drop function
    op.execute("DROP FUNCTION IF EXISTS current_user_id()")
    
    # Disable RLS
    op.execute("ALTER TABLE apps DISABLE ROW LEVEL SECURITY")
    op.execute("ALTER TABLE devices DISABLE ROW LEVEL SECURITY")
    op.execute("ALTER TABLE users DISABLE ROW LEVEL SECURITY")
```

### Step 2: Update Database Session to Set User Context

**File: `tronbyt_server/db/postgres.py`** (update PostgresDatabase class)
```python
from sqlalchemy import text
from uuid import UUID

class PostgresDatabase(DatabaseInterface):
    # ... existing code ...
    
    @contextmanager
    def get_session(self, user_id: UUID | None = None) -> Generator[Session, None, None]:
        """Get a database session with automatic cleanup and RLS context."""
        session = self.SessionLocal()
        try:
            # Set current user ID for RLS policies
            if user_id:
                session.execute(text("SET app.current_user_id = :user_id"), {"user_id": str(user_id)})
            
            yield session
            session.commit()
        except Exception:
            session.rollback()
            raise
        finally:
            # Reset context
            if user_id:
                session.execute(text("RESET app.current_user_id"))
            session.close()
    
    def get_user(self, username: str, current_user_id: UUID | None = None):
        """Get a user by username."""
        with self.get_session(user_id=current_user_id) as session:
            user_model = session.query(UserModel).filter(
                UserModel.username == username
            ).first()
            if user_model:
                return self._model_to_user(user_model)
            return None
```

### Step 3: Create Admin Role Support

**File: `alembic/versions/XXXX_add_admin_role.py`**
```python
"""Add admin role support."""
from alembic import op
import sqlalchemy as sa

revision = 'add_admin_role'
down_revision = 'add_rls_policies'  # Update with your last revision
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Add is_admin column
    op.add_column('users', sa.Column('is_admin', sa.Boolean(), nullable=False, server_default='false'))
    
    # Create index for faster admin lookups
    op.create_index('ix_users_is_admin', 'users', ['is_admin'])
    
    # Update RLS policies to allow admins to see all users
    op.execute("""
        DROP POLICY IF EXISTS users_select_own ON users;
    """)
    
    op.execute("""
        CREATE POLICY users_select_own ON users
            FOR SELECT
            USING (
                id = current_user_id() OR
                (SELECT is_admin FROM users WHERE id = current_user_id())
            );
    """)
    
    # Allow admins to bypass device/app policies
    op.execute("""
        DROP POLICY IF EXISTS devices_select_own ON devices;
    """)
    
    op.execute("""
        CREATE POLICY devices_select_own ON devices
            FOR SELECT
            USING (
                user_id = current_user_id() OR
                (SELECT is_admin FROM users WHERE id = current_user_id())
            );
    """)


def downgrade() -> None:
    op.drop_index('ix_users_is_admin', table_name='users')
    op.drop_column('users', 'is_admin')
```

**File: `tronbyt_server/db/postgres.py`** (update UserModel)
```python
class UserModel(Base):
    # ... existing columns ...
    is_admin = Column(Boolean, default=False, nullable=False, index=True)
```

---

## 2.2 SMS Authentication Implementation

### Tech Stack Decision
- **SMS Provider**: Twilio (most common, good documentation)
- **Alternative**: Can be swapped for AWS SNS, Vonage, etc.

### Step 1: Add Dependencies

**File: `pyproject.toml`**
```toml
dependencies = [
    # ... existing ...
    "twilio>=8.10.0",  # For SMS
    "redis>=6.4.0",  # For storing verification codes
]
```

### Step 2: Create SMS Service

**File: `tronbyt_server/services/__init__.py`**
```python
"""Services module."""
```

**File: `tronbyt_server/services/sms.py`**
```python
"""SMS service for sending verification codes."""
import os
import logging
from typing import Optional

try:
    from twilio.rest import Client
    TWILIO_AVAILABLE = True
except ImportError:
    TWILIO_AVAILABLE = False

logger = logging.getLogger(__name__)


class SMSService:
    """Service for sending SMS messages."""
    
    def __init__(self):
        self.account_sid = os.getenv("TWILIO_ACCOUNT_SID")
        self.auth_token = os.getenv("TWILIO_AUTH_TOKEN")
        self.from_number = os.getenv("TWILIO_PHONE_NUMBER")
        
        if not all([self.account_sid, self.auth_token, self.from_number]):
            logger.warning("Twilio credentials not configured. SMS features will be disabled.")
            self.client = None
        elif TWILIO_AVAILABLE:
            self.client = Client(self.account_sid, self.auth_token)
        else:
            logger.warning("Twilio library not installed. SMS features will be disabled.")
            self.client = None
    
    def send_verification_code(self, phone_number: str, code: str) -> bool:
        """
        Send a verification code via SMS.
        
        Args:
            phone_number: Phone number in E.164 format (e.g., +1234567890)
            code: 6-digit verification code
            
        Returns:
            True if sent successfully, False otherwise
        """
        if not self.client:
            logger.error("SMS service not configured")
            return False
        
        try:
            message = self.client.messages.create(
                body=f"Your Tronbyt verification code is: {code}. This code expires in 10 minutes.",
                from_=self.from_number,
                to=phone_number
            )
            logger.info(f"Verification code sent to {phone_number}. SID: {message.sid}")
            return True
        except Exception as e:
            logger.error(f"Failed to send SMS to {phone_number}: {e}")
            return False
    
    def send_password_reset_code(self, phone_number: str, code: str) -> bool:
        """Send password reset code via SMS."""
        if not self.client:
            return False
        
        try:
            message = self.client.messages.create(
                body=f"Your Tronbyt password reset code is: {code}. This code expires in 15 minutes.",
                from_=self.from_number,
                to=phone_number
            )
            logger.info(f"Password reset code sent to {phone_number}. SID: {message.sid}")
            return True
        except Exception as e:
            logger.error(f"Failed to send password reset SMS to {phone_number}: {e}")
            return False
```

### Step 3: Create Verification Code Service

**File: `tronbyt_server/services/verification.py`**
```python
"""Verification code management service."""
import secrets
import logging
from datetime import datetime, timedelta
from typing import Optional
from uuid import UUID

import redis

logger = logging.getLogger(__name__)


class VerificationCodeService:
    """Service for managing verification codes."""
    
    def __init__(self):
        redis_url = os.getenv("REDIS_URL")
        if redis_url:
            try:
                self.redis_client = redis.from_url(redis_url, decode_responses=True)
            except Exception as e:
                logger.error(f"Failed to connect to Redis: {e}")
                self.redis_client = None
        else:
            logger.warning("REDIS_URL not set. Verification codes will not persist across restarts.")
            self.redis_client = None
    
    def generate_code(self, length: int = 6) -> str:
        """Generate a random numeric code."""
        return ''.join([str(secrets.randbelow(10)) for _ in range(length)])
    
    def store_code(
        self,
        key: str,
        code: str,
        expires_in_seconds: int = 600,  # 10 minutes
        user_id: Optional[UUID] = None
    ) -> bool:
        """
        Store a verification code.
        
        Args:
            key: Unique key (e.g., phone number, email)
            code: Verification code
            expires_in_seconds: Code expiration time
            user_id: Optional user ID for tracking
        """
        if not self.redis_client:
            # Fallback to in-memory storage (not recommended for production)
            logger.warning("Using in-memory storage for verification codes")
            return False
        
        try:
            data = {
                "code": code,
                "created_at": datetime.utcnow().isoformat(),
                "user_id": str(user_id) if user_id else None,
            }
            import json
            self.redis_client.setex(
                f"verification:{key}",
                expires_in_seconds,
                json.dumps(data)
            )
            return True
        except Exception as e:
            logger.error(f"Failed to store verification code: {e}")
            return False
    
    def verify_code(self, key: str, code: str) -> tuple[bool, Optional[UUID]]:
        """
        Verify a code.
        
        Returns:
            Tuple of (is_valid, user_id)
        """
        if not self.redis_client:
            return False, None
        
        try:
            stored_data = self.redis_client.get(f"verification:{key}")
            if not stored_data:
                return False, None
            
            import json
            data = json.loads(stored_data)
            
            if data["code"] != code:
                return False, None
            
            # Code is valid, delete it (one-time use)
            self.redis_client.delete(f"verification:{key}")
            
            user_id = UUID(data["user_id"]) if data.get("user_id") else None
            return True, user_id
        except Exception as e:
            logger.error(f"Failed to verify code: {e}")
            return False, None
    
    def delete_code(self, key: str) -> bool:
        """Delete a verification code."""
        if not self.redis_client:
            return False
        
        try:
            self.redis_client.delete(f"verification:{key}")
            return True
        except Exception as e:
            logger.error(f"Failed to delete verification code: {e}")
            return False
```

### Step 4: Create SMS Authentication Endpoints

**File: `tronbyt_server/routers/auth.py`** (add new endpoints)
```python
"""Authentication router with SMS support."""
from fastapi import APIRouter, Depends, Form, HTTPException, status
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from typing import Annotated
import re

from tronbyt_server.services.sms import SMSService
from tronbyt_server.services.verification import VerificationCodeService
from tronbyt_server.db.postgres import PostgresDatabase
from tronbyt_server.models import User
import secrets
import string

router = APIRouter(prefix="/auth", tags=["auth"])

sms_service = SMSService()
verification_service = VerificationCodeService()


class PhoneNumberRequest(BaseModel):
    """Request model for phone number verification."""
    phone_number: str = Field(..., description="Phone number in E.164 format")


class VerifyCodeRequest(BaseModel):
    """Request model for code verification."""
    phone_number: str
    code: str = Field(..., min_length=6, max_length=6)


def normalize_phone_number(phone: str) -> str:
    """Normalize phone number to E.164 format."""
    # Remove all non-digit characters
    digits = re.sub(r'\D', '', phone)
    
    # If doesn't start with +, assume US number and add +1
    if not phone.startswith('+'):
        if len(digits) == 10:
            return f"+1{digits}"
        elif len(digits) == 11 and digits[0] == '1':
            return f"+{digits}"
    
    return phone if phone.startswith('+') else f"+{digits}"


@router.post("/sms/send-code")
async def send_verification_code(request: PhoneNumberRequest) -> JSONResponse:
    """
    Send verification code to phone number.
    
    This endpoint:
    1. Validates phone number format
    2. Generates 6-digit code
    3. Stores code in Redis (expires in 10 minutes)
    4. Sends SMS via Twilio
    """
    try:
        phone_number = normalize_phone_number(request.phone_number)
        
        # Validate E.164 format
        if not re.match(r'^\+[1-9]\d{1,14}$', phone_number):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid phone number format. Use E.164 format (e.g., +1234567890)"
            )
        
        # Generate 6-digit code
        code = verification_service.generate_code(6)
        
        # Store code
        if not verification_service.store_code(phone_number, code, expires_in_seconds=600):
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Failed to store verification code"
            )
        
        # Send SMS
        if not sms_service.send_verification_code(phone_number, code):
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Failed to send verification code"
            )
        
        return JSONResponse(
            status_code=status.HTTP_200_OK,
            content={
                "message": "Verification code sent",
                "phone_number": phone_number,  # Return normalized number
                # Don't return the code in production!
            }
        )
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Error sending verification code: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="An error occurred while sending verification code"
        )


@router.post("/sms/verify-code")
async def verify_code_and_login(request: VerifyCodeRequest) -> JSONResponse:
    """
    Verify code and create/login user.
    
    This endpoint:
    1. Verifies the code
    2. Creates user if doesn't exist (or logs in if exists)
    3. Returns JWT token
    """
    try:
        phone_number = normalize_phone_number(request.phone_number)
        code = request.code.strip()
        
        # Verify code
        is_valid, user_id = verification_service.verify_code(phone_number, code)
        
        if not is_valid:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid or expired verification code"
            )
        
        # Get or create user
        postgres_db = PostgresDatabase()
        
        # Check if user exists with this phone number
        with postgres_db.get_session() as session:
            from tronbyt_server.db.postgres import UserModel
            user_model = session.query(UserModel).filter(
                UserModel.phone_number == phone_number
            ).first()
            
            if not user_model:
                # Create new user
                username = f"user_{phone_number[-4:]}"  # Use last 4 digits as username
                # Ensure username is unique
                counter = 1
                original_username = username
                while session.query(UserModel).filter(UserModel.username == username).first():
                    username = f"{original_username}_{counter}"
                    counter += 1
                
                # Generate API key
                api_key = ''.join(
                    secrets.choice(string.ascii_letters + string.digits) 
                    for _ in range(32)
                )
                
                # Generate password hash (users won't use password, but required by model)
                from werkzeug.security import generate_password_hash
                password_hash = generate_password_hash(secrets.token_urlsafe(32))
                
                user_model = UserModel(
                    username=username,
                    email=f"{username}@tronbyt.local",  # Placeholder email
                    password_hash=password_hash,
                    api_key=api_key,
                    phone_number=phone_number,
                    phone_verified=True,
                )
                session.add(user_model)
                session.flush()
                user_id = user_model.id
            else:
                # Update phone verification status
                user_model.phone_verified = True
                user_id = user_model.id
        
        # Generate JWT token
        from tronbyt_server.dependencies import manager
        access_token = manager.create_access_token(
            data={"sub": user_model.username},
            expires=timedelta(days=30)
        )
        
        return JSONResponse(
            status_code=status.HTTP_200_OK,
            content={
                "access_token": access_token,
                "token_type": "bearer",
                "user": {
                    "id": str(user_id),
                    "username": user_model.username,
                    "phone_number": user_model.phone_number,
                    "phone_verified": user_model.phone_verified,
                }
            }
        )
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Error verifying code: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="An error occurred while verifying code"
        )


@router.post("/sms/resend-code")
async def resend_verification_code(request: PhoneNumberRequest) -> JSONResponse:
    """Resend verification code."""
    return await send_verification_code(request)
```

### Step 5: Update User Model for Phone Number

**File: `tronbyt_server/db/postgres.py`** (UserModel already has phone_number, verify it's there)

**File: `tronbyt_server/models/user.py`** (add phone_number if not present)
```python
class User(BaseModel):
    """Pydantic model for a user."""
    
    username: str = Field(pattern=r"^[A-Za-z0-9_-]+$")
    password: str
    email: str = ""
    phone_number: str | None = None  # Add this
    phone_verified: bool = False  # Add this
    devices: dict[str, Device] = {}
    api_key: str = ""
    theme_preference: Literal["light", "dark", "system"] = "system"
    system_repo_url: str = ""
    app_repo_url: str = ""
```

---

## 2.3 Password Reset via SMS

### Step 1: Add Password Reset Endpoints

**File: `tronbyt_server/routers/auth.py`** (add password reset endpoints)
```python
class PasswordResetRequest(BaseModel):
    """Request model for password reset."""
    phone_number: str
    code: str
    new_password: str = Field(..., min_length=8)


@router.post("/sms/request-password-reset")
async def request_password_reset(request: PhoneNumberRequest) -> JSONResponse:
    """
    Request password reset code via SMS.
    
    Note: This only works if user has phone number verified.
    """
    try:
        phone_number = normalize_phone_number(request.phone_number)
        
        # Check if user exists
        postgres_db = PostgresDatabase()
        with postgres_db.get_session() as session:
            from tronbyt_server.db.postgres import UserModel
            user_model = session.query(UserModel).filter(
                UserModel.phone_number == phone_number
            ).first()
            
            if not user_model:
                # Don't reveal if user exists (security best practice)
                return JSONResponse(
                    status_code=status.HTTP_200_OK,
                    content={"message": "If this phone number is registered, a reset code has been sent."}
                )
        
        # Generate reset code
        code = verification_service.generate_code(6)
        
        # Store code with user_id
        verification_service.store_code(
            f"password_reset:{phone_number}",
            code,
            expires_in_seconds=900,  # 15 minutes
            user_id=user_model.id
        )
        
        # Send SMS
        sms_service.send_password_reset_code(phone_number, code)
        
        return JSONResponse(
            status_code=status.HTTP_200_OK,
            content={"message": "If this phone number is registered, a reset code has been sent."}
        )
    except Exception as e:
        logger.error(f"Error requesting password reset: {e}")
        return JSONResponse(
            status_code=status.HTTP_200_OK,
            content={"message": "If this phone number is registered, a reset code has been sent."}
        )


@router.post("/sms/reset-password")
async def reset_password(request: PasswordResetRequest) -> JSONResponse:
    """Reset password using verification code."""
    try:
        phone_number = normalize_phone_number(request.phone_number)
        code = request.code.strip()
        new_password = request.new_password
        
        # Verify code
        is_valid, user_id = verification_service.verify_code(
            f"password_reset:{phone_number}",
            code
        )
        
        if not is_valid or not user_id:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid or expired reset code"
            )
        
        # Update password
        postgres_db = PostgresDatabase()
        with postgres_db.get_session() as session:
            from tronbyt_server.db.postgres import UserModel
            user_model = session.query(UserModel).filter(
                UserModel.id == user_id
            ).first()
            
            if not user_model:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="User not found"
                )
            
            # Update password
            from werkzeug.security import generate_password_hash
            user_model.password_hash = generate_password_hash(new_password)
        
        return JSONResponse(
            status_code=status.HTTP_200_OK,
            content={"message": "Password reset successfully"}
        )
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Error resetting password: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="An error occurred while resetting password"
        )
```

---

## 2.4 Rate Limiting & API Quotas

### Step 1: Create Rate Limiting Middleware

**File: `tronbyt_server/middleware/rate_limit.py`**
```python
"""Rate limiting middleware."""
import time
import logging
from typing import Callable
from fastapi import Request, HTTPException, status
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.responses import Response

import redis

logger = logging.getLogger(__name__)


class RateLimitMiddleware(BaseHTTPMiddleware):
    """Rate limiting middleware using Redis."""
    
    def __init__(self, app, redis_client=None):
        super().__init__(app)
        self.redis_client = redis_client
        if not redis_client:
            import os
            redis_url = os.getenv("REDIS_URL")
            if redis_url:
                self.redis_client = redis.from_url(redis_url, decode_responses=True)
    
    async def dispatch(self, request: Request, call_next: Callable) -> Response:
        # Skip rate limiting for health checks
        if request.url.path in ["/health", "/health/detailed"]:
            return await call_next(request)
        
        # Get user identifier
        user_id = self._get_user_id(request)
        if not user_id:
            # Rate limit by IP for unauthenticated requests
            user_id = f"ip:{request.client.host}"
        
        # Get rate limit config (can be per-endpoint or global)
        limit, window = self._get_rate_limit(request)
        
        if limit and window:
            key = f"rate_limit:{user_id}:{request.url.path}"
            
            if self.redis_client:
                # Use Redis sliding window
                current = self.redis_client.get(key)
                if current and int(current) >= limit:
                    raise HTTPException(
                        status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                        detail=f"Rate limit exceeded. Maximum {limit} requests per {window} seconds."
                    )
                
                # Increment counter
                pipe = self.redis_client.pipeline()
                pipe.incr(key)
                pipe.expire(key, window)
                pipe.execute()
        
        response = await call_next(request)
        return response
    
    def _get_user_id(self, request: Request) -> str | None:
        """Extract user ID from request."""
        # Try to get from JWT token
        auth_header = request.headers.get("Authorization")
        if auth_header:
            try:
                from tronbyt_server.dependencies import manager
                token = auth_header.replace("Bearer ", "")
                user_data = manager.get_current_user(token)
                if user_data:
                    return user_data.username
            except Exception:
                pass
        
        # Try to get from API key
        api_key = request.headers.get("X-API-Key") or request.query_params.get("api_key")
        if api_key:
            # Look up user by API key (you'll need to implement this)
            return f"api_key:{api_key[:8]}"  # Use first 8 chars as identifier
        
        return None
    
    def _get_rate_limit(self, request: Request) -> tuple[int, int]:
        """
        Get rate limit for endpoint.
        
        Returns:
            Tuple of (limit, window_seconds)
        """
        # Default limits
        limits = {
            "/auth/sms/send-code": (5, 300),  # 5 per 5 minutes
            "/auth/sms/verify-code": (10, 300),  # 10 per 5 minutes
            "/v0/devices": (100, 60),  # 100 per minute
            "/v0/devices/{device_id}/push": (50, 60),  # 50 per minute
        }
        
        # Check exact path first
        if request.url.path in limits:
            return limits[request.url.path]
        
        # Check pattern matches
        for pattern, (limit, window) in limits.items():
            if "{" in pattern:
                # Simple pattern matching (you might want to use regex)
                pattern_parts = pattern.split("/")
                path_parts = request.url.path.split("/")
                if len(pattern_parts) == len(path_parts):
                    matches = True
                    for p, path in zip(pattern_parts, path_parts):
                        if p.startswith("{") and p.endswith("}"):
                            continue
                        if p != path:
                            matches = False
                            break
                    if matches:
                        return (limit, window)
        
        # Default: 1000 requests per hour
        return (1000, 3600)
```

### Step 2: Add Rate Limiting to Application

**File: `tronbyt_server/main.py`**
```python
from tronbyt_server.middleware.rate_limit import RateLimitMiddleware

app = FastAPI(lifespan=lifespan)

# Add rate limiting middleware
app.add_middleware(RateLimitMiddleware)
```

### Step 3: Create API Usage Tracking

**File: `tronbyt_server/services/usage_tracking.py`**
```python
"""API usage tracking service."""
import logging
from datetime import datetime, timedelta
from typing import Optional
from uuid import UUID

import redis

logger = logging.getLogger(__name__)


class UsageTrackingService:
    """Service for tracking API usage per user."""
    
    def __init__(self):
        import os
        redis_url = os.getenv("REDIS_URL")
        if redis_url:
            try:
                self.redis_client = redis.from_url(redis_url, decode_responses=True)
            except Exception as e:
                logger.error(f"Failed to connect to Redis: {e}")
                self.redis_client = None
        else:
            self.redis_client = None
    
    def track_api_call(self, user_id: UUID, endpoint: str) -> None:
        """Track an API call."""
        if not self.redis_client:
            return
        
        try:
            # Track daily usage
            today = datetime.utcnow().strftime("%Y-%m-%d")
            key = f"usage:{user_id}:{today}"
            self.redis_client.incr(key)
            self.redis_client.expire(key, 86400 * 2)  # Keep for 2 days
            
            # Track monthly usage
            month = datetime.utcnow().strftime("%Y-%m")
            month_key = f"usage:{user_id}:{month}"
            self.redis_client.incr(month_key)
            self.redis_client.expire(month_key, 86400 * 35)  # Keep for 35 days
            
            # Track per-endpoint usage
            endpoint_key = f"usage:{user_id}:{endpoint}:{today}"
            self.redis_client.incr(endpoint_key)
            self.redis_client.expire(endpoint_key, 86400 * 2)
        except Exception as e:
            logger.error(f"Failed to track API call: {e}")
    
    def get_daily_usage(self, user_id: UUID, date: Optional[str] = None) -> int:
        """Get daily API usage count."""
        if not self.redis_client:
            return 0
        
        if not date:
            date = datetime.utcnow().strftime("%Y-%m-%d")
        
        key = f"usage:{user_id}:{date}"
        count = self.redis_client.get(key)
        return int(count) if count else 0
    
    def get_monthly_usage(self, user_id: UUID, month: Optional[str] = None) -> int:
        """Get monthly API usage count."""
        if not self.redis_client:
            return 0
        
        if not month:
            month = datetime.utcnow().strftime("%Y-%m")
        
        key = f"usage:{user_id}:{month}"
        count = self.redis_client.get(key)
        return int(count) if count else 0
```

### Step 4: Add Usage Tracking to API Endpoints

**File: `tronbyt_server/routers/api.py`** (add usage tracking)
```python
from tronbyt_server.services.usage_tracking import UsageTrackingService

usage_tracker = UsageTrackingService()

@router.get("/devices")
def list_devices(
    auth: tuple[User | None, Device | None] = Depends(get_user_and_device_from_api_key),
) -> dict[str, list[dict[str, Any]]]:
    user, _ = auth
    if not user:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="User not found"
        )
    
    # Track usage
    if hasattr(user, 'id'):
        usage_tracker.track_api_call(user.id, "/v0/devices")
    
    devices = user.devices
    metadata = [get_device_payload(device) for device in devices.values()]
    return {"devices": metadata}
```

---

## 2.5 Security Enhancements

### Step 1: Add CORS Configuration

**File: `tronbyt_server/main.py`**
```python
from fastapi.middleware.cors import CORSMiddleware

app = FastAPI(lifespan=lifespan)

# CORS configuration
app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        "https://app.tronbyt.com",
        "https://*.tronbyt.com",
        "http://localhost:3000",  # Next.js dev
        "http://localhost:3001",  # Alternative port
    ],
    allow_credentials=True,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "X-API-Key"],
    expose_headers=["X-RateLimit-Limit", "X-RateLimit-Remaining", "X-RateLimit-Reset"],
)
```

### Step 2: Add Security Headers Middleware

**File: `tronbyt_server/middleware/security.py`**
```python
"""Security headers middleware."""
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import Response


class SecurityHeadersMiddleware(BaseHTTPMiddleware):
    """Add security headers to all responses."""
    
    async def dispatch(self, request: Request, call_next):
        response = await call_next(request)
        
        # Security headers
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["X-XSS-Protection"] = "1; mode=block"
        response.headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains"
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; "
            "script-src 'self' 'unsafe-inline' 'unsafe-eval'; "
            "style-src 'self' 'unsafe-inline'; "
            "img-src 'self' data: https:; "
            "font-src 'self' data:;"
        )
        
        return response
```

**File: `tronbyt_server/main.py`**
```python
from tronbyt_server.middleware.security import SecurityHeadersMiddleware

app.add_middleware(SecurityHeadersMiddleware)
```

### Step 3: Add Input Validation

**File: `tronbyt_server/utils/validation.py`**
```python
"""Input validation utilities."""
import re
from typing import Optional


def validate_phone_number(phone: str) -> bool:
    """Validate phone number format."""
    # E.164 format: +[country code][number]
    pattern = r'^\+[1-9]\d{1,14}$'
    return bool(re.match(pattern, phone))


def validate_device_id(device_id: str) -> bool:
    """Validate device ID format (8 hex characters)."""
    pattern = r'^[a-fA-F0-9]{8}$'
    return bool(re.match(pattern, device_id))


def sanitize_input(input_str: str, max_length: Optional[int] = None) -> str:
    """Sanitize user input."""
    # Remove null bytes
    sanitized = input_str.replace('\x00', '')
    
    # Trim whitespace
    sanitized = sanitized.strip()
    
    # Limit length
    if max_length:
        sanitized = sanitized[:max_length]
    
    return sanitized
```

---

## 2.6 Environment Variables

**File: `.env.example`** (add new variables)
```bash
# Database
DATABASE_URL=postgresql://user:password@host:5432/dbname
USE_POSTGRES=1

# Storage
STORAGE_TYPE=spaces
SPACES_ENDPOINT=https://nyc3.digitaloceanspaces.com
SPACES_KEY=your_spaces_key
SPACES_SECRET=your_spaces_secret
SPACES_BUCKET=tronbyt-storage
SPACES_REGION=nyc3

# SMS (Twilio)
TWILIO_ACCOUNT_SID=your_account_sid
TWILIO_AUTH_TOKEN=your_auth_token
TWILIO_PHONE_NUMBER=+1234567890

# Redis
REDIS_URL=redis://localhost:6379/0

# Security
SECRET_KEY=your_secret_key_here
ALLOWED_ORIGINS=https://app.tronbyt.com,https://*.tronbyt.com
```

---

## Testing Checklist

- [ ] Test SMS code sending (verify Twilio integration)
- [ ] Test code verification and user creation
- [ ] Test password reset flow
- [ ] Test rate limiting (verify 429 responses)
- [ ] Test RLS policies (users can't access other users' data)
- [ ] Test admin access (admin can see all users)
- [ ] Test CORS (verify Next.js can call API)
- [ ] Test security headers (check response headers)

---

## Next Steps

1. **Set up Twilio account** and get credentials
2. **Configure Redis** (DigitalOcean managed Redis or self-hosted)
3. **Run Alembic migrations** to add RLS and admin role
4. **Test SMS flow** with real phone numbers
5. **Update frontend** to use SMS authentication (Phase 4)

## Notes

- **SMS Provider Alternative**: To use AWS SNS instead of Twilio, create `tronbyt_server/services/sms_aws.py` with similar interface
- **Rate Limiting**: Consider using `slowapi` library for more advanced rate limiting features
- **Verification Codes**: Consider using TOTP (Time-based One-Time Password) for more secure codes
