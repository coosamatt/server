#!/bin/bash
# Monitor DigitalOcean App Platform deployment

APP_ID="ea2fa9c7-fd11-469f-955c-52cd4533a9d7"

echo "🔍 Monitoring Tronbyt Server Deployment"
echo "======================================"
echo "App ID: $APP_ID"
echo ""

# Check app status
echo "📊 App Status:"
doctl apps get $APP_ID --format ID,Spec.Name,InProgressDeployment.ID
echo ""

# Try to get deployment logs
echo "📋 Build Logs:"
doctl apps logs $APP_ID --type build 2>&1 | tail -30 || echo "Build not started yet or logs not available"
echo ""

echo "📋 Runtime Logs:"
doctl apps logs $APP_ID --type run 2>&1 | tail -20 || echo "App not running yet"
echo ""

echo "🔗 View in browser:"
echo "https://cloud.digitalocean.com/apps/$APP_ID"
echo ""

echo "💡 To follow logs in real-time:"
echo "  doctl apps logs $APP_ID --type build --follow"
echo "  doctl apps logs $APP_ID --type run --follow"
