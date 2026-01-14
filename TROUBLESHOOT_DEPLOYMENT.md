# Troubleshooting Failed Deployment

## App ID
`ea2fa9c7-fd11-469f-955c-52cd4533a9d7`

## Common Issues & Solutions

### 1. GitHub Not Connected

**Symptom**: Build fails immediately, no logs available

**Solution**:
1. Go to: https://cloud.digitalocean.com/apps/ea2fa9c7-fd11-469f-955c-52cd4533a9d7/settings
2. Check "Source" section
3. If GitHub shows "Not connected", click "Edit" and connect your GitHub account
4. Grant access to `coosamatt/server` repository

### 2. Check Build Logs in Web Console

The CLI might not show logs if deployment failed early. Check the web console:

1. Visit: https://cloud.digitalocean.com/apps/ea2fa9c7-fd11-469f-955c-52cd4533a9d7
2. Click on the failed deployment
3. Check "Build Logs" tab
4. Look for error messages

### 3. Dockerfile Issues

**Common problems**:
- Dockerfile path incorrect
- Build timeout (Basic plan has limited resources)
- Missing dependencies

**Check**:
```bash
# Verify Dockerfile exists in repo
curl -s https://api.github.com/repos/coosamatt/server/contents/Dockerfile
```

### 4. Port Configuration

App Platform expects the app to listen on port 8080 by default, but your app uses 8000.

**Fix**: Update app.yaml to specify HTTP port:

```yaml
services:
  - name: web
    # ... existing config ...
    http_port: 8000  # Add this
```

### 5. Health Check Failing

The health check might be timing out.

**Fix**: Increase initial delay or verify `/health` endpoint works:

```yaml
health_check:
  http_path: /health
  initial_delay_seconds: 120  # Increase from 60
  period_seconds: 10
  timeout_seconds: 10  # Increase from 5
```

### 6. Resource Limits (Basic Plan)

The Basic XXS plan has limited resources. If build fails with memory errors:

**Options**:
1. Upgrade to Basic XS ($12/month)
2. Optimize Dockerfile
3. Use pre-built Docker image instead

## Quick Fixes to Try

### Fix 1: Add HTTP Port
```bash
# Edit app.yaml and add http_port: 8000 under services[0]
```

### Fix 2: Update and Redeploy
```bash
# Update the app with fixes
doctl apps update ea2fa9c7-fd11-469f-955c-52cd4533a9d7 --spec app.yaml

# Or create a new deployment
doctl apps create-deployment ea2fa9c7-fd11-469f-955c-52cd4533a9d7
```

### Fix 3: Delete and Recreate
```bash
# If all else fails, delete and start fresh
doctl apps delete ea2fa9c7-fd11-469f-955c-52cd4533a9d7

# Then redeploy
doctl apps create --spec app.yaml
```

## Check Web Console

The web console will have the most detailed error information:

**URL**: https://cloud.digitalocean.com/apps/ea2fa9c7-fd11-469f-955c-52cd4533a9d7

Look for:
- Red error messages
- Build logs
- Deployment history
- Activity feed

## Next Steps

1. **Check web console** for specific error message
2. **Verify GitHub connection** in app settings
3. **Check build logs** in the Activity tab
4. **Share the error** and we can fix it together
