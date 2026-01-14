#!/bin/bash
# Quick script to push code and trigger deployment

set -e

echo "🚀 Push Code to GitHub and Deploy"
echo "=================================="
echo ""

# Check if we're in a git repo
if [ ! -d .git ]; then
    echo "❌ Not a git repository. Initializing..."
    git init
    git remote add origin https://github.com/coosamatt/server.git 2>/dev/null || echo "Remote might already exist"
fi

# Check current remote
echo "📋 Current remotes:"
git remote -v
echo ""

# Check if coosamatt/server remote exists
if ! git remote | grep -q "deploy\|coosamatt"; then
    echo "➕ Adding deploy remote..."
    git remote add deploy https://github.com/coosamatt/server.git 2>/dev/null || \
    git remote set-url deploy https://github.com/coosamatt/server.git
fi

# Check git status
echo "📋 Git Status:"
git status --short | head -10
echo ""

# Ask if user wants to proceed
read -p "⚠️  This will push to coosamatt/server. Continue? (y/n) " -n 1 -r
echo ""
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Cancelled."
    exit 0
fi

# Stage all files
echo "📦 Staging files..."
git add -A

# Check if there are changes
if git diff --cached --quiet; then
    echo "ℹ️  No changes to commit. Checking if we need to push..."
else
    # Commit
    echo "💾 Committing changes..."
    git commit -m "Add DigitalOcean App Platform deployment configuration" || echo "Nothing to commit"
fi

# Push to deploy remote
echo "📤 Pushing to GitHub..."
echo "⚠️  Note: You may need to force push if the repos have diverged"
echo ""

read -p "Force push? (y/n) " -n 1 -r
echo ""
if [[ $REPLY =~ ^[Yy]$ ]]; then
    git push deploy main --force || git push deploy HEAD:main --force
else
    git push deploy main || git push deploy HEAD:main
fi

echo ""
echo "✅ Code pushed!"
echo ""
echo "🔄 Deployment should trigger automatically (deploy_on_push: true)"
echo "   Or manually trigger:"
echo "   doctl apps create-deployment ea2fa9c7-fd11-469f-955c-52cd4533a9d7"
echo ""
