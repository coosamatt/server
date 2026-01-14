#!/bin/bash
# Quick deployment script for DigitalOcean App Platform

set -e

echo "🚀 Tronbyt Server - DigitalOcean Deployment"
echo "============================================"
echo ""

# Check if doctl is installed
if ! command -v doctl &> /dev/null; then
    echo "❌ doctl is not installed"
    echo "Install it with: brew install doctl (macOS) or see DO_DEPLOYMENT_GUIDE.md"
    exit 1
fi

# Check if authenticated
if ! doctl auth list &> /dev/null; then
    echo "❌ Not authenticated with DigitalOcean"
    echo "Run: doctl auth init"
    exit 1
fi

# Check if app.yaml exists
if [ ! -f "app.yaml" ]; then
    echo "❌ app.yaml not found"
    echo "Please create app.yaml first (see DO_DEPLOYMENT_GUIDE.md)"
    exit 1
fi

# Check if SECRET_KEY needs to be updated
if grep -q "CHANGE_THIS_TO_A_RANDOM_SECRET_KEY" app.yaml; then
    echo "⚠️  WARNING: SECRET_KEY in app.yaml needs to be updated!"
    echo ""
    read -p "Generate a new secret key now? (y/n) " -n 1 -r
    echo ""
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        SECRET_KEY=$(python3 -c "import secrets; print(secrets.token_urlsafe(32))")
        if [[ "$OSTYPE" == "darwin"* ]]; then
            # macOS
            sed -i '' "s/CHANGE_THIS_TO_A_RANDOM_SECRET_KEY/$SECRET_KEY/g" app.yaml
        else
            # Linux
            sed -i "s/CHANGE_THIS_TO_A_RANDOM_SECRET_KEY/$SECRET_KEY/g" app.yaml
        fi
        echo "✅ Secret key generated and updated in app.yaml"
    else
        echo "Please update SECRET_KEY in app.yaml before deploying"
        exit 1
    fi
fi

# Check if GitHub repo is set
if grep -q "YOUR_GITHUB_USERNAME" app.yaml; then
    echo "⚠️  WARNING: GitHub repository not configured in app.yaml"
    echo "Please update the 'repo' field in app.yaml with your GitHub username/repo"
    exit 1
fi

echo "📋 Deployment Configuration:"
echo "----------------------------"
grep -E "(name:|repo:|branch:|instance_size_slug:)" app.yaml | sed 's/^/  /'
echo ""

read -p "Continue with deployment? (y/n) " -n 1 -r
echo ""
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Deployment cancelled"
    exit 0
fi

echo ""
echo "🔨 Creating app on DigitalOcean..."
echo ""

# Create the app
APP_OUTPUT=$(doctl apps create --spec app.yaml 2>&1)
APP_ID=$(echo "$APP_OUTPUT" | grep -oE '[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}' | head -1)

if [ -z "$APP_ID" ]; then
    echo "❌ Failed to create app"
    echo "$APP_OUTPUT"
    exit 1
fi

echo "✅ App created successfully!"
echo ""
echo "📱 App ID: $APP_ID"
echo ""

# Wait a moment for the app to initialize
echo "⏳ Waiting for app to initialize..."
sleep 5

# Get app URL
echo ""
echo "🔍 Fetching app details..."
APP_URL=$(doctl apps get "$APP_ID" --format ActiveDeployment.LiveURL --no-header 2>/dev/null || echo "Not available yet")

echo ""
echo "✅ Deployment Complete!"
echo "======================"
echo ""
echo "App ID: $APP_ID"
echo "App URL: $APP_URL"
echo ""
echo "📊 Useful Commands:"
echo "  View logs:        doctl apps logs $APP_ID --type run --follow"
echo "  Check status:     doctl apps get $APP_ID"
echo "  View in browser:  https://cloud.digitalocean.com/apps/$APP_ID"
echo ""
echo "💡 Next Steps:"
echo "  1. Wait for the build to complete (check logs above)"
echo "  2. Visit your app URL once deployment is active"
echo "  3. Create your admin user on first visit"
echo ""
