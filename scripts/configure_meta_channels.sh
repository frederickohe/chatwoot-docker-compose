#!/usr/bin/env bash
# Seed Chatwoot Super Admin Meta configs so WhatsApp Embedded Signup and
# Instagram Business Login work from Settings → Inboxes.
#
# Reads secrets from Chatwoot .env and (optionally) Autobus .env on the VPS.
# Does not print secret values.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AUTOBUS_ENV="${AUTOBUS_ENV:-/var/www/autobus/.env}"
CHATWOOT_ENV="${CHATWOOT_ENV:-$ROOT/.env}"

env_get() {
  local file="$1" key="$2"
  [ -f "$file" ] || return 0
  # last matching assignment wins; strip CR and surrounding quotes
  grep -E "^${key}=" "$file" | tail -n 1 | cut -d= -f2- | tr -d '\r' | sed -e 's/^["'\'']//' -e 's/["'\'']$//'
}

FB_APP_ID="$(env_get "$CHATWOOT_ENV" FB_APP_ID)"
FB_APP_SECRET="$(env_get "$CHATWOOT_ENV" FB_APP_SECRET)"
FB_VERIFY_TOKEN="$(env_get "$CHATWOOT_ENV" FB_VERIFY_TOKEN)"
IG_VERIFY_TOKEN="$(env_get "$CHATWOOT_ENV" IG_VERIFY_TOKEN)"

# Prefer Autobus Meta/Instagram app credentials when present.
META_APP_ID="$(env_get "$AUTOBUS_ENV" META_APP_ID)"
META_APP_SECRET="$(env_get "$AUTOBUS_ENV" META_APP_SECRET)"
META_WHATSAPP_CONFIG_ID="$(env_get "$AUTOBUS_ENV" META_WHATSAPP_CONFIG_ID)"
INSTAGRAM_APP_ID="$(env_get "$AUTOBUS_ENV" INSTAGRAM_APP_ID)"
INSTAGRAM_APP_SECRET="$(env_get "$AUTOBUS_ENV" INSTAGRAM_APP_SECRET)"

WHATSAPP_APP_ID="${META_APP_ID:-$FB_APP_ID}"
WHATSAPP_APP_SECRET="${META_APP_SECRET:-$FB_APP_SECRET}"
INSTAGRAM_VERIFY_TOKEN="${IG_VERIFY_TOKEN}"

if [ -z "$WHATSAPP_APP_ID" ] || [ -z "$WHATSAPP_APP_SECRET" ]; then
  echo "[chatwoot-meta] skip WhatsApp ES: missing FB/META app id or secret" >&2
fi
if [ -z "$INSTAGRAM_APP_ID" ] || [ -z "$INSTAGRAM_APP_SECRET" ]; then
  echo "[chatwoot-meta] skip Instagram: missing INSTAGRAM_APP_ID / INSTAGRAM_APP_SECRET in $AUTOBUS_ENV" >&2
fi

# Export for the ruby runner (values never echo'd).
export WHATSAPP_APP_ID WHATSAPP_APP_SECRET META_WHATSAPP_CONFIG_ID
export INSTAGRAM_APP_ID INSTAGRAM_APP_SECRET INSTAGRAM_VERIFY_TOKEN
export FB_APP_ID FB_APP_SECRET FB_VERIFY_TOKEN IG_VERIFY_TOKEN

docker compose -f "$ROOT/docker-compose.yml" exec -T \
  -e WHATSAPP_APP_ID \
  -e WHATSAPP_APP_SECRET \
  -e META_WHATSAPP_CONFIG_ID \
  -e INSTAGRAM_APP_ID \
  -e INSTAGRAM_APP_SECRET \
  -e INSTAGRAM_VERIFY_TOKEN \
  -e FB_APP_ID \
  -e FB_APP_SECRET \
  -e FB_VERIFY_TOKEN \
  -e IG_VERIFY_TOKEN \
  rails bundle exec rails runner - <<'RUBY'
def set_config!(name, value)
  return if value.nil? || value.to_s.strip.empty? || value.to_s.start_with?('replace_')

  row = InstallationConfig.find_or_initialize_by(name: name)
  row.value = value
  row.save!
  puts "[chatwoot-meta] set #{name}"
end

set_config!('FB_APP_ID', ENV['FB_APP_ID'])
set_config!('FB_APP_SECRET', ENV['FB_APP_SECRET'])
set_config!('IG_VERIFY_TOKEN', ENV['IG_VERIFY_TOKEN'])

set_config!('WHATSAPP_APP_ID', ENV['WHATSAPP_APP_ID'])
set_config!('WHATSAPP_APP_SECRET', ENV['WHATSAPP_APP_SECRET'])
set_config!('WHATSAPP_CONFIGURATION_ID', ENV['META_WHATSAPP_CONFIG_ID'])
set_config!('WHATSAPP_API_VERSION', 'v22.0')

set_config!('INSTAGRAM_APP_ID', ENV['INSTAGRAM_APP_ID'])
set_config!('INSTAGRAM_APP_SECRET', ENV['INSTAGRAM_APP_SECRET'])
set_config!('INSTAGRAM_VERIFY_TOKEN', ENV['INSTAGRAM_VERIFY_TOKEN'])

Account.find_each do |account|
  begin
    account.enable_features('whatsapp_embedded_signup')
    account.save!
    puts "[chatwoot-meta] enabled whatsapp_embedded_signup for account #{account.id} #{account.name}"
  rescue StandardError => e
    puts "[chatwoot-meta] feature flag skip account #{account.id}: #{e.class}: #{e.message}"
  end
end

GlobalConfig.clear_cache if defined?(GlobalConfig)
puts '[chatwoot-meta] done'
RUBY
