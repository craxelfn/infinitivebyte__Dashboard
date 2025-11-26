#!/bin/bash
set -euxo pipefail

curl -fsSL https://rpm.nodesource.com/setup_20.x | bash -
dnf install -y nodejs git

npm install -g pm2

APP_DIR="/home/ec2-user/app"

if [ ! -d "${APP_DIR}" ]; then
  git clone ${repository_url} "${APP_DIR}"
fi

cd "${APP_DIR}"
git pull || true

cat <<EOF > .env.production
NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY=${clerk_publishable_key}
CLERK_SECRET_KEY=${clerk_secret_key}
EOF

cp .env.production .env

npm install
npm run build

PORT=3000 pm2 start npm --name "nextjs" -- start || pm2 restart "nextjs"
pm2 save

