ARG NODE_VERSION=20-alpine

FROM node:${NODE_VERSION} AS deps
WORKDIR /app
COPY dashboard/package*.json ./
RUN npm ci
COPY dashboard ./
COPY agencies_agency_rows.csv contacts_contact_rows.csv ./data/

FROM node:${NODE_VERSION} AS builder
WORKDIR /app
ENV NEXT_TELEMETRY_DISABLED=1 \
    DATA_DIR=/app/data
COPY --from=deps /app /app
RUN npm run build

FROM node:${NODE_VERSION} AS runner
WORKDIR /app
ENV NODE_ENV=production \
    NEXT_TELEMETRY_DISABLED=1 \
    DATA_DIR=/app/data \
    PORT=3000

COPY --from=builder /app/.next ./.next
COPY --from=deps /app/public ./public
COPY --from=deps /app/node_modules ./node_modules
COPY --from=deps /app/package*.json ./
COPY --from=deps /app/data ./data

EXPOSE 3000
CMD ["npm", "run", "start"]

