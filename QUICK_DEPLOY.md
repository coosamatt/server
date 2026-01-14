# Quick Deploy to DigitalOcean - 5 Minute Guide

## Prerequisites Check
```bash
# 1. Install doctl (if not installed)
brew install doctl  # macOS
# or see: https://docs.digitalocean.com/reference/doctl/how-to/install/

# 2. Authenticate
doctl auth init
# Enter your API token from: https://cloud.digitalocean.com/account/api/tokens
```

## Quick Deploy (3 Steps)

### Step 1: Update app.yaml
Edit `app.yaml` and change:
- `YOUR_GITHUB_USERNAME` → Your actual GitHub username
- `CHANGE_THIS_TO_A_RANDOM_SECRET_KEY` → Generate one with:
  ```bash
  python3 -c "import secrets; print(secrets.token_urlsafe(32))"
  ```

### Step 2: Run Deployment Script
```bash
./deploy-to-do.sh
```

### Step 3: Wait & Access
- Wait for build to complete (~5-10 minutes)
- Visit the app URL shown in output
- Create admin user on first visit

## Manual Deploy (Alternative)

```bash
# 1. Generate secret key
SECRET_KEY=$(python3 -c "import secrets; print(secrets.token_urlsafe(32))")

# 2. Update app.yaml with your GitHub repo and secret key

# 3. Deploy
doctl apps create --spec app.yaml

# 4. Get app ID and URL
APP_ID=$(doctl apps list --format ID,Spec.Name --no-header | grep tronbyt-server | awk '{print $1}')
doctl apps get $APP_ID --format ActiveDeployment.LiveURL
```

## Common Commands

```bash
# Get your app ID
APP_ID=$(doctl apps list --format ID,Spec.Name --no-header | grep tronbyt-server | awk '{print $1}')

# View logs
doctl apps logs $APP_ID --type run --follow

# Check status
doctl apps get $APP_ID

# Restart (create new deployment)
doctl apps create-deployment $APP_ID

# Update app
doctl apps update $APP_ID --spec app.yaml

# Delete app (careful!)
doctl apps delete $APP_ID
```

## Troubleshooting

**Build fails?**
```bash
doctl apps logs $APP_ID --type build
```

**App won't start?**
```bash
doctl apps logs $APP_ID --type run
```

**Health check failing?**
- Verify `/health` endpoint exists (it does in this codebase)
- Increase `initial_delay_seconds` in app.yaml if app takes time to start

## Cost

- **Basic XXS**: $5/month
- **Storage**: 3GB included (1GB users + 2GB data)
- **Bandwidth**: 1TB included

Total: **~$5/month**

## Next Steps After Deployment

1. ✅ Test the app at the provided URL
2. ✅ Create admin user
3. ✅ Add your first device
4. ✅ (Optional) Set up custom domain
5. ✅ (Optional) Set up monitoring

## Need Help?

See full guide: `DO_DEPLOYMENT_GUIDE.md`
