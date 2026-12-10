#!/bin/sh
# Xcode Cloud runs this after cloning. It writes the git-ignored Secrets.xcconfig from the workflow's environment
# variables, so that the app knows its server.
set -eu
: "${SUPABASE_URL:?Set SUPABASE_URL in the workflow: Edit Workflow, Environment, Environment Variables}"
: "${SUPABASE_ANON_KEY:?Set SUPABASE_ANON_KEY (the publishable key) in the workflow: Edit Workflow, Environment, Environment Variables}"
# In an xcconfig file // starts a comment.
url=$(printf '%s' "$SUPABASE_URL" | sed 's|//|/$()/|')
printf 'SUPABASE_URL = %s\nSUPABASE_ANON_KEY = %s\n' "$url" "$SUPABASE_ANON_KEY" \
    > "$(dirname "$0")/../sitescope/Resources/Secrets.xcconfig"
