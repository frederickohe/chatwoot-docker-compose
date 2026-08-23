# frozen_string_literal: true

# Autobus: Chatwoot sits behind Caddy, which terminates TLS.
# Without this, OmniAuth / Facebook / Instagram callbacks 500 with:
#   ActionController::Redirecting::UnsafeRedirectError
#   Unsafe redirect to "https://chatwoot.useautobus.com/app/login?error=access-denied"
# because Rails saw the request as http://<container-or-ip> and FRONTEND_URL is https://...

require 'ipaddr'
require 'uri'

Rails.application.config.action_dispatch.trusted_proxies = [
  '127.0.0.1',
  '::1',
  IPAddr.new('10.0.0.0/8'),
  IPAddr.new('172.16.0.0/12'),
  IPAddr.new('192.168.0.0/16')
]

frontend = ENV.fetch('FRONTEND_URL', '').to_s.strip.chomp('/')
frontend_host = begin
  URI.parse(frontend).host
rescue URI::InvalidURIError
  nil
end

if frontend_host.present?
  Rails.application.config.hosts << frontend_host
  # Do not set action_controller.allowed_redirect_hosts here.
  # Chatwoot is on Rails 7.1, which rejects that key at boot:
  #   Invalid option key: allowed_redirect_hosts=
  # Unsafe HTTPS redirects are handled by AutobusFrontendRedirect below.
end

module AutobusFrontendRedirect
  def redirect_to(options = {}, response_options = {})
    frontend_url = ENV.fetch('FRONTEND_URL', '').to_s.strip.chomp('/')
    if options.is_a?(String) && frontend_url.present? && options.start_with?(frontend_url)
      response_options = response_options.merge(allow_other_host: true)
    end
    super
  end
end

Rails.application.config.to_prepare do
  next unless defined?(ApplicationController)
  next if ApplicationController.ancestors.include?(AutobusFrontendRedirect)

  ApplicationController.prepend(AutobusFrontendRedirect)
end
