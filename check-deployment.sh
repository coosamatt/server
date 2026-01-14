#!/bin/bash
# Check deployment status and logs

APP_ID="ea2fa9c7-fd11-469f-955c-52cd4533a9d7"

echo "🔍 Tronbyt Server Deployment Status"
echo "===================================="
echo ""

# Get latest deployment
echo "📊 Latest Deployments:"
doctl apps list-deployments $APP_ID --format ID,Phase,Progress.TotalSteps,CreatedAt | head -3
echo ""

# Get deployment ID
DEPLOY_ID=$(doctl apps list-deployments $APP_ID --format ID --no-header | head -1)

if [ -z "$DEPLOY_ID" ]; then
    echo "❌ No deployments found"
    exit 1
fi

echo "📋 Deployment ID: $DEPLOY_ID"
echo ""

# Get deployment details
echo "📋 Deployment Details:"
doctl apps get-deployment $APP_ID $DEPLOY_ID
echo ""

# Try to get build logs
echo "📋 Build Logs (last 30 lines):"
doctl apps logs $APP_ID --type build --deployment $DEPLOY_ID 2>&1 | tail -30 || echo "Build logs not available yet"
echo ""

# Try to get run logs
echo "📋 Runtime Logs (last 20 lines):"
doctl apps logs $APP_ID --type run --deployment $DEPLOY_ID 2>&1 | tail -20 || echo "Runtime logs not available yet"
echo ""

echo "🔗 View in browser:"
echo "https://cloud.digitalocean.com/apps/$APP_ID"
echo ""

echo "💡 To follow logs:"
echo "  doctl apps logs $APP_ID --type build --deployment $DEPLOY_ID --follow"
echo "  doctl apps logs $APP_ID --type run --deployment $DEPLOY_ID --follow"
