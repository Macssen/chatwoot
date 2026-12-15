# Trusted Google exchange for a trusted first-party frontend that runs Google sign-in itself.
# Every route requires the shared service secret as a Bearer token. Off unless configured through the environment.
class TrustedGoogleExchangeController < ActionController::API
  MAX_ID_TOKEN_LENGTH = 8192
  MAX_FIELD_LENGTH = 256

  rescue_from CustomExceptions::TrustedGoogleExchange do |exception|
    render json: exception.to_hash, status: exception.http_status
  end

  before_action :ensure_enabled
  before_action :authenticate_service

  def exchange
    render json: service.exchange(id_token: string_param(:idToken, MAX_ID_TOKEN_LENGTH), nonce: string_param(:nonce, MAX_FIELD_LENGTH))
  end

  def revoke
    service.revoke(
      client: string_param(:client, MAX_FIELD_LENGTH),
      uid: request.headers['uid'],
      access_token: request.headers['access-token'],
      header_client: request.headers['client']
    )
    head :no_content
  end

  private

  def exchange_config
    @exchange_config ||= TrustedGoogleExchange::Config.new
  end

  def service
    TrustedGoogleExchange::Service.new(config: exchange_config)
  end

  def ensure_enabled
    raise error('NOT_FOUND', 'Not found', :not_found) unless exchange_config.enabled?
  end

  def authenticate_service
    presented = request.authorization.to_s.delete_prefix('Bearer ')
    return if presented.present? && ActiveSupport::SecurityUtils.secure_compare(presented, exchange_config.secret)

    raise error('INVALID_SERVICE_CREDENTIAL', 'Missing or invalid service credential', :unauthorized)
  end

  def string_param(key, max_length)
    value = params[key]
    return value if value.is_a?(String) && value.present? && value.length <= max_length

    raise error('INVALID_BODY', "#{key} must be a non-empty string", :bad_request)
  end

  def error(code, message, status)
    CustomExceptions::TrustedGoogleExchange.new(code, message, status)
  end
end
