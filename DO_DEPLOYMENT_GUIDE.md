# Deploying Tronbyt Server to DigitalOcean App Platform ($5/month)

This guide will help you deploy the current Tronbyt Server to DigitalOcean App Platform using the DO CLI.

## Prerequisites

1. **DigitalOcean Account**: Sign up at https://www.digitalocean.com
2. **DO CLI (doctl)**: Install the DigitalOcean CLI tool
3. **GitHub Repository**: Your code should be in a GitHub repository (public or private)
4. **Docker Hub or GitHub Container Registry**: For storing Docker images (optional, can build from source)

## Step 1: Install DigitalOcean CLI

### macOS
```bash
brew install doctl
```

### Linux
```bash
cd ~
wget https://github.com/digitalocean/doctl/releases/download/v1.104.0/doctl-1.104.0-linux-amd64.tar.gz
tar xf doctl-1.104.0-linux-amd64.tar.gz
sudo mv doctl /usr/local/bin
```

### Windows
Download from: https://github.com/digitalocean/doctl/releases

### Verify Installation
```bash
doctl version
```

## Step 2: Authenticate with DigitalOcean

```bash
# Initialize authentication
doctl auth init

# This will prompt for your API token
# Get your token from: https://cloud.digitalocean.com/account/api/tokens
# Click "Generate New Token" and give it a name, then copy the token
```

## Step 3: Create App Platform Spec File

Create a file called `app.yaml` in your project root:

**File: `app.yaml`**
```yaml
name: tronbyt-server
region: nyc

# Services (your main application)
services:
  - name: web
    github:
      repo: your-username/tronbyt-server  # Update with your GitHub repo
      branch: main  # or your default branch
      deploy_on_push: true  # Auto-deploy on push to main
    
    # Build from Dockerfile
    dockerfile_path: ./Dockerfile
    
    # Use Basic plan ($5/month)
    instance_count: 1
    instance_size_slug: basic-xxs  # $5/month plan
    
    # Health check
    health_check:
      http_path: /health
      initial_delay_seconds: 30
      period_seconds: 10
      timeout_seconds: 5
      success_threshold: 1
      failure_threshold: 3
    
    # HTTP routes
    routes:
      - path: /
    
    # Environment variables
    envs:
      - key: PRODUCTION
        value: "1"
        scope: RUN_TIME
      
      - key: SERVER_HOSTNAME
        value: ${_APP_URL}  # DO provides this automatically
        scope: RUN_TIME
      
      - key: SERVER_PORT
        value: "8000"
        scope: RUN_TIME
      
      - key: LOG_LEVEL
        value: "INFO"
        scope: RUN_TIME
      
      - key: WEB_CONCURRENCY
        value: "1"  # Basic plan supports 1 worker
        scope: RUN_TIME
      
      - key: ENABLE_USER_REGISTRATION
        value: "0"  # Set to "1" to allow open registration
        scope: RUN_TIME
      
      - key: SYSTEM_APPS_REPO
        value: "https://github.com/tronbyt/apps.git"
        scope: RUN_TIME
      
      - key: SECRET_KEY
        value: "CHANGE_THIS_TO_A_RANDOM_SECRET_KEY"  # IMPORTANT: Change this!
        scope: RUN_TIME
        type: SECRET
    
    # Persistent storage volumes
    # Note: Basic plan has limited storage, but volumes are available
    volumes:
      - name: users-data
        mount_path: /app/users
        size_gigabytes: 1  # 1GB should be enough for SQLite DB and user files
      
      - name: app-data
        mount_path: /app/data
        size_gigabytes: 2  # 2GB for system apps, webp images, firmware

# No databases needed (using SQLite)
# No Redis needed (using in-memory sync)
```

## Step 4: Generate a Secure Secret Key

```bash
# Generate a random secret key
python3 -c "import secrets; print(secrets.token_urlsafe(32))"
```

Copy the output and update the `SECRET_KEY` value in `app.yaml`.

## Step 5: Update app.yaml with Your Repository

Edit `app.yaml` and update:
- `repo: your-username/tronbyt-server` → Your actual GitHub repo path
- `branch: main` → Your default branch name

## Step 6: Connect GitHub (First Time Only)

If this is your first time deploying from GitHub:

```bash
# List your GitHub accounts
doctl apps list-registry

# If you need to connect GitHub
# This will open a browser for GitHub OAuth
doctl registry login
```

Alternatively, you can connect GitHub through the DO web console:
1. Go to https://cloud.digitalocean.com/apps
2. Click "Create App"
3. Connect your GitHub account
4. Then use the CLI for subsequent deployments

## Step 7: Deploy the Application

### Option A: Deploy from app.yaml (Recommended)

```bash
# Create the app from spec file
doctl apps create --spec app.yaml

# This will output an app ID, save it for later
# Example output: "12345678-1234-1234-1234-123456789012"
```

### Option B: Create App Interactively

If you prefer to create it step-by-step:

```bash
# Create app (will prompt for details)
doctl apps create \
  --spec app.yaml \
  --wait
```

## Step 8: Monitor Deployment

```bash
# Get your app ID from the previous step
APP_ID="your-app-id-here"

# Check app status
doctl apps get $APP_ID

# View deployment logs
doctl apps logs $APP_ID --type run

# Follow logs in real-time
doctl apps logs $APP_ID --type run --follow
```

## Step 9: Get Your App URL

```bash
# Get app details including URL
doctl apps get $APP_ID --format ID,Spec.Name,ActiveDeployment.LiveURL

# Or just get the URL
doctl apps get $APP_ID --format ActiveDeployment.LiveURL
```

Your app will be available at: `https://your-app-name-xxxxx.ondigitalocean.app`

## Step 10: Update Environment Variables (If Needed)

```bash
# List current env vars
doctl apps get $APP_ID --format Spec.Services

# Update an environment variable
doctl apps update $APP_ID --spec app.yaml

# Or update via web console at:
# https://cloud.digitalocean.com/apps/$APP_ID/settings
```

## Step 11: Access Your Application

1. **First Time Setup**: Visit your app URL
2. **Create Admin User**: You'll be prompted to create the admin user
3. **Default Credentials**: 
   - Username: `admin`
   - Password: (set during first-time setup)

## Managing Your Deployment

### View App Status
```bash
doctl apps get $APP_ID
```

### View Logs
```bash
# Application logs
doctl apps logs $APP_ID --type run

# Build logs
doctl apps logs $APP_ID --type build

# Follow logs
doctl apps logs $APP_ID --type run --follow
```

### Update Application
```bash
# After pushing to GitHub, DO will auto-deploy if deploy_on_push is true
# Or manually trigger deployment:
doctl apps create-deployment $APP_ID
```

### Scale Application
Edit `app.yaml` and update:
```yaml
instance_size_slug: basic-xs  # Upgrade to $12/month for more resources
instance_count: 2  # Add more instances (costs more)
```

Then update:
```bash
doctl apps update $APP_ID --spec app.yaml
```

### View Costs
```bash
# Check your current usage
doctl apps get $APP_ID --format Spec.Services[0].InstanceSizeSlug

# View billing in web console:
# https://cloud.digitalocean.com/account/billing
```

## Troubleshooting

### App Won't Start

1. **Check Logs**:
```bash
doctl apps logs $APP_ID --type run
```

2. **Check:
   - Health check endpoint `/health` is working
   - Environment variables are set correctly
   - Volumes are mounted properly

### Database Issues

1. **Check Volume Mounts**:
```bash
doctl apps get $APP_ID --format Spec.Services[0].Volumes
```

2. **Verify SQLite File**:
   - The database should be at `/app/users/usersdb.sqlite`
   - Check if volume is mounted correctly

### Build Failures

1. **Check Build Logs**:
```bash
doctl apps logs $APP_ID --type build
```

2. **Common Issues**:
   - Dockerfile path incorrect
   - Missing dependencies
   - Build timeout (increase if needed)

### Health Check Failing

1. **Verify Health Endpoint**:
   - Add a simple `/health` endpoint if missing
   - Should return 200 OK

2. **Check Health Check Settings**:
```yaml
health_check:
  http_path: /health
  initial_delay_seconds: 60  # Increase if app takes time to start
```

## Cost Optimization

### Current Setup ($5/month)
- **Basic XXS Instance**: $5/month
- **Storage**: Included (up to 3GB total)
- **Bandwidth**: 1TB included

### If You Need More Resources

Upgrade to **Basic XS** ($12/month):
```yaml
instance_size_slug: basic-xs
```

Or **Professional XS** ($12/month with better performance):
```yaml
instance_size_slug: professional-xs
```

## Backup Strategy

### Manual Backup

Since you're using SQLite, you can backup the database:

1. **Download Volume Data** (via DO console or API)
2. **Or use a backup script** that runs periodically

### Automated Backups (Future)

Consider adding:
- Scheduled database backups to Spaces
- Automated volume snapshots
- Export to external storage

## Environment Variables Reference

| Variable | Description | Default |
|----------|-------------|---------|
| `PRODUCTION` | Production mode | `1` |
| `SERVER_HOSTNAME` | Server hostname | Auto-set by DO |
| `SERVER_PORT` | Server port | `8000` |
| `LOG_LEVEL` | Logging level | `INFO` |
| `WEB_CONCURRENCY` | Uvicorn workers | `1` |
| `ENABLE_USER_REGISTRATION` | Open registration | `0` |
| `SYSTEM_APPS_REPO` | System apps repo | `https://github.com/tronbyt/apps.git` |
| `SECRET_KEY` | Session secret | **REQUIRED** |
| `MAX_USERS` | Max users | `100` |
| `DB_FILE` | Database path | `users/usersdb.sqlite` |
| `USERS_DIR` | Users directory | `users` |
| `DATA_DIR` | Data directory | `data` |

## Quick Reference Commands

```bash
# Get app ID
APP_ID=$(doctl apps list --format ID,Spec.Name --no-header | grep tronbyt-server | awk '{print $1}')

# View logs
doctl apps logs $APP_ID --type run --follow

# Restart app
doctl apps create-deployment $APP_ID

# Update app
doctl apps update $APP_ID --spec app.yaml

# Delete app (careful!)
doctl apps delete $APP_ID
```

## Next Steps

1. ✅ Deploy to DO App Platform
2. ✅ Test the application
3. ✅ Set up custom domain (optional, costs extra)
4. ✅ Configure backups
5. ✅ Set up monitoring/alerts

## Custom Domain (Optional)

To add a custom domain:

1. **In DO Console**:
   - Go to your app → Settings → Domains
   - Add your domain
   - Follow DNS setup instructions

2. **Via CLI**:
```bash
doctl apps create-domain $APP_ID --domain yourdomain.com
```

## Support

- **DO Documentation**: https://docs.digitalocean.com/products/app-platform/
- **DO CLI Docs**: https://docs.digitalocean.com/reference/doctl/
- **Community**: https://www.digitalocean.com/community/tags/app-platform

---

## Alternative: Deploy from Docker Image

If you prefer to use a pre-built Docker image instead of building from source:

```yaml
services:
  - name: web
    image:
      registry_type: DOCKER_HUB  # or GITHUB_CONTAINER_REGISTRY
      registry: your-dockerhub-username
      repository: tronbyt-server
      tag: latest
    # ... rest of config same as above
```

Then build and push your image:
```bash
docker build -t your-dockerhub-username/tronbyt-server:latest .
docker push your-dockerhub-username/tronbyt-server:latest
```
