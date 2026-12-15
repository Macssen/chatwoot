# Exchanges a Google ID token, obtained by a trusted frontend that runs Google sign-in itself, for a Chatwoot session
# of the same user. Chatwoot verifies the ID token on its own (Google keys, issuer, expiry, audience, verified email,
# hosted domain or allowed address, nonce, single use) and never creates users.
#
# The session is a regular devise_token_auth client with its own expiry, so it can be revoked alone without touching
# the user's dashboard sessions or their permanent API access token.
class TrustedGoogleExchange::Service
  SOURCE = 'trusted_google'.freeze
  USED_TOKEN_KEY = 'TRUSTED_GOOGLE_EXCHANGE::USED::%<digest>s'.freeze

  pattr_initialize [:config!]

  def exchange(id_token:, nonce:)
    payload = verify(id_token, nonce)
    claim_single_use!(id_token, payload['exp'])
    user = find_user!(payload['email'])

    { accessToken: issue_session(user), user: user_json(user), accounts: accounts_json(user) }
  end

  # Revokes a session issued by #exchange. Other sessions of the user are left untouched.
  def revoke(client:, uid:, access_token:, header_client:)
    user = User.find_by(uid: uid) if uid.present? && header_client == client
    raise error('INVALID_SESSION', 'Unknown, expired or foreign session', :unauthorized) unless exchanged_session?(user, client, access_token)

    user.tokens.delete(client)
    user.save!
  end

  private

  def exchanged_session?(user, client, access_token)
    session = user&.tokens&.dig(client)&.with_indifferent_access
    session.present? && session[:source] == SOURCE && user.valid_token?(access_token.to_s, client)
  end

  def verify(id_token, nonce)
    payload = Google::Auth::IDTokens.verify_oidc(id_token, aud: config.audiences)
    raise invalid_id_token unless payload['email_verified'] == true && payload['email'].present?
    raise invalid_id_token unless ActiveSupport::SecurityUtils.secure_compare(payload['nonce'].to_s, nonce)
    raise error('DOMAIN_NOT_ALLOWED', 'The account is not allowed to use this exchange', :forbidden) unless allowed?(payload)

    payload
  rescue Google::Auth::IDTokens::KeySourceError
    raise error('GOOGLE_KEYS_UNAVAILABLE', 'Google signing keys could not be fetched', :service_unavailable)
  rescue Google::Auth::IDTokens::VerificationError
    raise invalid_id_token
  end

  # hd is what proves a Workspace account: a consumer Google account can hold a verified corporate address.
  def allowed?(payload)
    email = payload['email'].downcase
    hosted_domain = payload['hd'].to_s.downcase
    workspace_member = hosted_domain.present? && config.hosted_domains.include?(hosted_domain) && email.end_with?("@#{hosted_domain}")
    workspace_member || config.allowed_emails.include?(email)
  end

  # Each frontend tracks single use on its own: the same ID token may also be presented to other services.
  def claim_single_use!(id_token, expires_at)
    key = format(USED_TOKEN_KEY, digest: Digest::SHA256.hexdigest(id_token))
    ttl = [expires_at.to_i - Time.current.to_i, 1].max
    raise error('ID_TOKEN_ALREADY_USED', 'The ID token was already exchanged', :unauthorized) unless Redis::Alfred.set(key, 1, nx: true, ex: ttl)
  end

  def find_user!(email)
    user = User.from_email(email)
    raise error('USER_NOT_FOUND', 'No Chatwoot user with this email', :forbidden) if user.blank?
    raise error('USER_NOT_ALLOWED', 'Super admins cannot use this exchange', :forbidden) if user.is_a?(SuperAdmin)
    raise error('USER_NOT_CONFIRMED', 'The Chatwoot user has not confirmed the account', :forbidden) unless user.confirmed?
    raise error('TWO_FACTOR_AUTHENTICATION_REQUIRED', 'The user requires two-factor authentication', :forbidden) if user.mfa_enabled?

    user
  end

  def issue_session(user)
    token = user.create_token(lifespan: config.ttl, source: SOURCE)
    headers = user.update_auth_headers(token.token, token.client)
    {
      'access-token' => headers['access-token'], 'client' => token.client, 'uid' => user.uid,
      'expiry' => headers['expiry'], 'tokenType' => 'Bearer'
    }
  end

  def user_json(user)
    { id: user.id, email: user.email, name: user.name, confirmed: user.confirmed? }
  end

  def accounts_json(user)
    user.account_users.includes(:account).map do |account_user|
      { id: account_user.account_id, name: account_user.account.name, role: account_user.role, customRoleId: account_user.custom_role_id }
    end
  end

  def invalid_id_token
    error('INVALID_ID_TOKEN', 'The ID token is invalid or expired', :unauthorized)
  end

  def error(code, message, status)
    CustomExceptions::TrustedGoogleExchange.new(code, message, status)
  end
end
