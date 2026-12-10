# Signed OAuth state: carries the account, the inbox flow and the site the seller chose until the callback.
module Mercadolibre::IntegrationHelper
  STATE_TTL = 15.minutes

  def generate_mercadolibre_state(account_id:, flow:, site_id:)
    payload = { sub: account_id, flow: flow, site_id: site_id, exp: STATE_TTL.from_now.to_i }
    JWT.encode(payload, Rails.application.secret_key_base, 'HS256')
  end

  def decode_mercadolibre_state(token)
    JWT.decode(token.to_s, Rails.application.secret_key_base, true, algorithm: 'HS256').first
  rescue JWT::DecodeError
    nil
  end
end
