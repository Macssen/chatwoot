require 'rails_helper'

RSpec.describe 'Trusted Google exchange', type: :request do
  let(:secret) { 'a' * 40 }
  let(:env) do
    {
      TRUSTED_GOOGLE_EXCHANGE_ENABLED: 'true', TRUSTED_GOOGLE_EXCHANGE_SECRET: secret,
      TRUSTED_GOOGLE_EXCHANGE_AUDIENCES: 'frontend.apps.googleusercontent.com',
      TRUSTED_GOOGLE_EXCHANGE_HOSTED_DOMAINS: 'example.com', TRUSTED_GOOGLE_EXCHANGE_ALLOWED_EMAILS: 'soporte@gmail.com',
      TRUSTED_GOOGLE_EXCHANGE_TTL: 30.days.to_i.to_s
    }
  end
  let(:account) { create(:account) }
  let!(:user) { create(:user, email: 'vendedor@example.com', account: account, role: :agent) }
  let(:id_token) { "header.#{SecureRandom.hex(16)}.signature" }
  let(:claims) do
    { 'email' => 'Vendedor@example.com', 'email_verified' => true, 'hd' => 'example.com', 'nonce' => 'n-1', 'exp' => 10.minutes.from_now.to_i }
  end
  let(:service_headers) { { 'Authorization' => "Bearer #{secret}" } }

  before { allow(Google::Auth::IDTokens).to receive(:verify_oidc).and_return(claims) }

  def exchange(token: id_token, nonce: 'n-1', headers: service_headers)
    post '/trusted-google/exchange', params: { idToken: token, nonce: nonce }, headers: headers, as: :json
  end

  def error_code
    response.parsed_body.dig('error', 'code')
  end

  context 'when the exchange is not configured' do
    it 'answers 404 while disabled' do
      exchange
      expect(response).to have_http_status(:not_found)
    end

    it 'fails closed when enabled with a short secret' do
      with_modified_env env.merge(TRUSTED_GOOGLE_EXCHANGE_SECRET: 'short') do
        exchange(headers: { 'Authorization' => 'Bearer short' })
      end
      expect(response).to have_http_status(:not_found)
    end

    it 'fails closed when the session would outlive a dashboard session' do
      with_modified_env env.merge(TRUSTED_GOOGLE_EXCHANGE_TTL: (DeviseTokenAuth.token_lifespan.to_i + 1).to_s) do
        exchange
      end
      expect(response).to have_http_status(:not_found)
    end
  end

  context 'when enabled' do
    around { |example| with_modified_env(env) { example.run } }

    it 'issues a session for the user that works on the application API' do
      exchange

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      session = body['accessToken']
      expect(session).to include('uid' => user.uid, 'tokenType' => 'Bearer')
      expect(session['expiry'].to_i).to be_within(60).of(30.days.from_now.to_i)
      expect(body['user']).to eq('id' => user.id, 'email' => user.email, 'name' => user.name, 'confirmed' => true)
      expect(body['accounts']).to eq([{ 'id' => account.id, 'name' => account.name, 'role' => 'agent', 'customRoleId' => nil }])

      get "/api/v1/accounts/#{account.id}/conversations", headers: session.slice('access-token', 'client', 'uid')
      expect(response).to have_http_status(:ok)
    end

    it 'verifies the ID token against the configured audiences' do
      exchange
      expect(Google::Auth::IDTokens).to have_received(:verify_oidc).with(id_token, aud: ['frontend.apps.googleusercontent.com'])
    end

    it 'accepts an allowed address outside the hosted domain' do
      create(:user, email: 'soporte@gmail.com', account: account)
      claims.merge!('email' => 'soporte@gmail.com', 'hd' => nil)

      exchange

      expect(response).to have_http_status(:ok)
    end

    it 'rejects a wrong service secret' do
      exchange(headers: { 'Authorization' => "Bearer #{'b' * 40}" })
      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq('INVALID_SERVICE_CREDENTIAL')
    end

    it 'rejects a missing ID token' do
      post '/trusted-google/exchange', params: { nonce: 'n-1' }, headers: service_headers, as: :json
      expect(response).to have_http_status(:bad_request)
      expect(error_code).to eq('INVALID_BODY')
    end

    it 'rejects an ID token Google did not sign' do
      allow(Google::Auth::IDTokens).to receive(:verify_oidc).and_raise(Google::Auth::IDTokens::SignatureError)
      exchange
      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq('INVALID_ID_TOKEN')
    end

    it 'rejects an unverified email' do
      claims['email_verified'] = false
      exchange
      expect(error_code).to eq('INVALID_ID_TOKEN')
    end

    it 'rejects a nonce that does not match the ID token' do
      exchange(nonce: 'other')
      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq('INVALID_ID_TOKEN')
    end

    it 'rejects accounts outside the hosted domains and allowed addresses' do
      claims.merge!('email' => 'alguien@gmail.com', 'hd' => nil)
      exchange
      expect(response).to have_http_status(:forbidden)
      expect(error_code).to eq('DOMAIN_NOT_ALLOWED')
    end

    it 'rejects an address that does not belong to its hd' do
      claims['email'] = 'vendedor@otra.com'
      exchange
      expect(error_code).to eq('DOMAIN_NOT_ALLOWED')
    end

    it 'accepts each ID token only once' do
      exchange
      exchange
      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq('ID_TOKEN_ALREADY_USED')
    end

    it 'never creates users' do
      claims['email'] = 'nuevo@example.com'
      expect { exchange }.not_to change(User, :count)
      expect(response).to have_http_status(:forbidden)
      expect(error_code).to eq('USER_NOT_FOUND')
    end

    it 'rejects users that did not confirm their account' do
      user.update!(confirmed_at: nil)
      exchange
      expect(error_code).to eq('USER_NOT_CONFIRMED')
    end

    it 'rejects super admins' do
      create(:super_admin, email: 'admin@example.com')
      claims['email'] = 'admin@example.com'
      exchange
      expect(error_code).to eq('USER_NOT_ALLOWED')
    end

    it 'does not bypass two-factor authentication' do
      user.update!(otp_required_for_login: true)
      exchange
      expect(error_code).to eq('TWO_FACTOR_AUTHENTICATION_REQUIRED')
    end
  end

  describe 'revoke' do
    around { |example| with_modified_env(env) { example.run } }

    def revoke(session, client: session['client'])
      post '/trusted-google/revoke', params: { client: client },
                                     headers: service_headers.merge(session.slice('access-token', 'client', 'uid')), as: :json
    end

    it 'ends only the exchanged session' do
      exchange
      session = response.parsed_body['accessToken']
      dashboard = user.reload.create_new_auth_token

      revoke(session)
      expect(response).to have_http_status(:no_content)

      get '/api/v1/profile', headers: session.slice('access-token', 'client', 'uid')
      expect(response).to have_http_status(:unauthorized)
      get '/api/v1/profile', headers: dashboard.slice('access-token', 'client', 'uid')
      expect(response).to have_http_status(:ok)
    end

    it 'refuses to revoke sessions it did not issue' do
      dashboard = user.create_new_auth_token

      revoke(dashboard)

      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq('INVALID_SESSION')
      expect(user.reload.tokens).to have_key(dashboard['client'])
    end

    it 'refuses a client that does not match the session headers' do
      exchange
      session = response.parsed_body['accessToken']

      revoke(session, client: 'otro')

      expect(error_code).to eq('INVALID_SESSION')
    end
  end
end
