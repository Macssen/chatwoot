require 'rails_helper'

RSpec.describe 'MercadoLibre authorization API', type: :request do
  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:url) { "/api/v1/accounts/#{account.id}/mercadolibre/authorization" }

  around do |example|
    InstallationConfig.where(name: %w[MERCADOLIBRE_APP_ID MERCADOLIBRE_APP_SECRET]).delete_all
    GlobalConfig.clear_cache
    with_modified_env(MERCADOLIBRE_APP_ID: '777', MERCADOLIBRE_APP_SECRET: 's3cr3t') { example.run }
  end

  it 'builds the authorization url on the domain of the chosen country with the installation app' do
    post url, params: { flow: 'post_sale', site_id: 'MLB' }, headers: administrator.create_new_auth_token, as: :json

    authorize_url = response.parsed_body['url']
    expect(authorize_url).to start_with('https://auth.mercadolivre.com.br/authorization?')
    expect(authorize_url).to include('client_id=777')
    expect(authorize_url).to include(CGI.escape("#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/mercadolibre/callback"))
    expect(decode_state(authorize_url)).to include('sub' => account.id, 'flow' => 'post_sale', 'site_id' => 'MLB')
  end

  it 'rejects an unsupported country' do
    post url, params: { flow: 'pre_sale', site_id: 'XXX' }, headers: administrator.create_new_auth_token, as: :json

    expect(response).to have_http_status(:bad_request)
  end

  def decode_state(authorize_url)
    state = Rack::Utils.parse_query(URI(authorize_url).query)['state']
    JWT.decode(state, Rails.application.secret_key_base, true, algorithm: 'HS256').first
  end
end
