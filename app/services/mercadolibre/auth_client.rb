# OAuth against the installation's MercadoLibre app, configured once in super admin. Sellers only authorize it.
# The app is shared by every site; the authorization page lives on the seller's country domain.
# https://developers.mercadolibre.com.ar/es_ar/autenticacion-y-autorizacion
class Mercadolibre::AuthClient
  AUTHORIZE_DOMAINS = {
    'MLA' => 'auth.mercadolibre.com.ar',
    'MLB' => 'auth.mercadolivre.com.br',
    'MLM' => 'auth.mercadolibre.com.mx',
    'MLC' => 'auth.mercadolibre.cl',
    'MCO' => 'auth.mercadolibre.com.co',
    'MLU' => 'auth.mercadolibre.com.uy',
    'MPE' => 'auth.mercadolibre.com.pe'
  }.freeze
  TOKEN_URL = 'https://api.mercadolibre.com/oauth/token'.freeze

  class InvalidGrantError < StandardError; end

  def self.redirect_uri
    "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/mercadolibre/callback"
  end

  def self.app_id
    GlobalConfigService.load('MERCADOLIBRE_APP_ID', nil).presence || raise('MERCADOLIBRE_APP_ID is not configured')
  end

  def authorize_url(state:, site_id:)
    query = { response_type: 'code', client_id: self.class.app_id, redirect_uri: self.class.redirect_uri, state: state }
    "https://#{AUTHORIZE_DOMAINS.fetch(site_id)}/authorization?#{query.to_query}"
  end

  def exchange_code(code)
    request_token(grant_type: 'authorization_code', code: code, redirect_uri: self.class.redirect_uri)
  end

  # MercadoLibre refresh tokens are single use: every refresh returns a new one that must be persisted.
  def refresh(refresh_token)
    request_token(grant_type: 'refresh_token', refresh_token: refresh_token)
  end

  private

  def request_token(params)
    response = HTTParty.post(
      TOKEN_URL,
      body: params.merge(client_id: self.class.app_id, client_secret: app_secret),
      headers: { 'Accept' => 'application/json', 'Content-Type' => 'application/x-www-form-urlencoded' }
    )
    json = response.parsed_response
    raise InvalidGrantError, json['message'] if response.code == 400 && json.is_a?(Hash) && json['error'] == 'invalid_grant'
    raise "MercadoLibre token request failed (#{response.code}): #{response.body}" unless response.success?

    {
      seller_id: json['user_id'],
      access_token: json['access_token'],
      refresh_token: json['refresh_token'],
      expires_at: Time.current + json['expires_in'].to_i.seconds
    }
  end

  def app_secret
    GlobalConfigService.load('MERCADOLIBRE_APP_SECRET', nil).presence || raise('MERCADOLIBRE_APP_SECRET is not configured')
  end
end
