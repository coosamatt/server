# Fix: Build Error - Non-Zero Exit

## Problem
The build is failing because the GitHub repo `coosamatt/server` still has the **Go-based Dockerfile**, but you're trying to deploy **Python code**.

## Error Details
```
error building image: could not save file: copying file: read /proc/1/attr/current: invalid argument
command exited with code 1
✘ build failed
```

This happens because:
1. GitHub repo has Go code (Dockerfile uses `golang:1.25-alpine`)
2. Your local code is Python (Dockerfile uses `debian:trixie-slim` and Python)
3. DO is building the wrong Dockerfile

## Solution: Push Python Code to GitHub

### Quick Method (Recommended)
```bash
./push-and-deploy.sh
```

This script will:
1. Add/update the deploy remote
2. Stage all files
3. Commit changes
4. Push to `coosamatt/server`
5. Trigger deployment

### Manual Method

#### Step 1: Add Remote (if needed)
```bash
git remote add deploy https://github.com/coosamatt/server.git
# Or if it exists:
git remote set-url deploy https://github.com/coosamatt/server.git
```

#### Step 2: Stage and Commit
```bash
git add -A
git commit -m "Add Python-based Tronbyt Server with DO deployment config"
```

#### Step 3: Push
```bash
# If repos have diverged, you may need to force push:
git push deploy main --force

# Or normal push:
git push deploy main
```

#### Step 4: Trigger Deployment
```bash
# Auto-deploys if deploy_on_push: true, or manually:
doctl apps create-deployment ea2fa9c7-fd11-469f-955c-52cd4533a9d7
```

## Verify Fix

After pushing, check that the correct Dockerfile is in GitHub:
```bash
curl -s "https://raw.githubusercontent.com/coosamatt/server/main/Dockerfile" | head -5
```

Should show:
```
# syntax=docker/dockerfile:1.5

FROM debian:trixie-slim AS builder
```

NOT:
```
FROM --platform=$BUILDPLATFORM tonistiigi/xx:1.9.0 AS xx
```

## Alternative: Use Different Branch

If you want to keep the Go code in `main`, push Python code to a different branch:

```bash
git checkout -b python-version
git push deploy python-version
```

Then update `app.yaml`:
```yaml
branch: python-version
```

## After Fix

Once the correct code is pushed:
1. ✅ Build should succeed
2. ✅ App will deploy
3. ✅ You can access it at the provided URL
4. ✅ Create admin user on first visit

## Monitor Deployment

```bash
APP_ID="ea2fa9c7-fd11-469f-955c-52cd4533a9d7"
doctl apps logs $APP_ID --type build --follow
```
