class Api::V1::Accounts::Mercadolibre::AuthorizationsController < Api::V1::Accounts::OauthAuthorizationController
  include Mercadolibre::IntegrationHelper

  def create
    flow = params.require(:flow)
    site_id = params.require(:site_id)
    raise ActionController::BadRequest, "Invalid flow: #{flow}" unless Channel::Mercadolibre.flows.key?(flow)
    raise ActionController::BadRequest, "Unsupported site: #{site_id}" unless Mercadolibre::AuthClient::AUTHORIZE_DOMAINS.key?(site_id)

    state = generate_mercadolibre_state(account_id: Current.account.id, flow: flow, site_id: site_id)
    render json: { success: true, url: Mercadolibre::AuthClient.new.authorize_url(state: state, site_id: site_id) }
  end
end
