# Environment-only settings of the trusted Google exchange. Enabled but incomplete settings disable the routes
# (fail closed), so a missing secret, audience or allow-list never opens the endpoint.
class TrustedGoogleExchange::Config
  MIN_SECRET_LENGTH = 32
  DEFAULT_TTL = 12.hours.to_i

  def enabled?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('TRUSTED_GOOGLE_EXCHANGE_ENABLED', false)) && complete?
  end

  def secret
    ENV.fetch('TRUSTED_GOOGLE_EXCHANGE_SECRET', '')
  end

  # Google OAuth client IDs accepted as the ID token audience
  def audiences
    list('TRUSTED_GOOGLE_EXCHANGE_AUDIENCES')
  end

  # Google Workspace domains accepted through the hd claim
  def hosted_domains
    list('TRUSTED_GOOGLE_EXCHANGE_HOSTED_DOMAINS').map(&:downcase)
  end

  # Exact addresses accepted regardless of hd (support accounts outside the customer's Workspace)
  def allowed_emails
    list('TRUSTED_GOOGLE_EXCHANGE_ALLOWED_EMAILS').map(&:downcase)
  end

  # Lifetime of the issued session, in seconds. Never longer than a regular dashboard session.
  def ttl
    ENV.fetch('TRUSTED_GOOGLE_EXCHANGE_TTL', DEFAULT_TTL).to_i
  end

  private

  def complete?
    secret.length >= MIN_SECRET_LENGTH && audiences.any? && (hosted_domains.any? || allowed_emails.any?) &&
      ttl.positive? && ttl <= DeviseTokenAuth.token_lifespan.to_i
  end

  def list(name)
    ENV.fetch(name, '').split(',').map(&:strip).reject(&:empty?)
  end
end
