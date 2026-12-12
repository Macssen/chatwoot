# Imports a pre-sale question into the pre_sale inbox. One conversation per (buyer, item).
# Each question accepts exactly one answer, so the incoming message tracks whether it was answered
# (from Chatwoot or from MercadoLibre directly) and the question's MercadoLibre status in its additional_attributes.
# https://developers.mercadolibre.com.ar/es_ar/gestiona-preguntas-respuestas
class Mercadolibre::QuestionService
  include Mercadolibre::ConversationHelpers

  # Questions in these states can't be answered: new ones are skipped and imported ones keep the status for agents and bots.
  CLOSED_STATUSES = %w[BANNED DELETED DISABLED UNDER_REVIEW].freeze
  MAX_VARIATIONS = 100

  pattr_initialize [:channel!, :question_id!]

  def perform
    question_message = find_question_message
    if question_message
      update_status(question_message)
    else
      return if CLOSED_STATUSES.include?(question['status']) || question['text'].blank?

      question_message = create_question_message
    end
    import_external_answer(question_message) if external_answer?(question_message)
  end

  private

  def question
    @question ||= channel.client.question(question_id)
  end

  def buyer_id
    question.dig('from', 'id') || question['buyer_id']
  end

  def find_question_message
    channel.inbox.messages.find_by(source_id: "q-#{question['id']}")
  end

  def create_question_message
    conversation.messages.create!(
      account_id: channel.account_id,
      inbox_id: channel.inbox.id,
      message_type: :incoming,
      sender: contact_inbox.contact,
      content: question['text'],
      source_id: "q-#{question['id']}",
      content_attributes: { mercadolibre_question_id: question['id'] },
      additional_attributes: { mercadolibre_question_id: question['id'], mercadolibre_question_status: question['status'],
                               mercadolibre_answered: false }
    )
  end

  def update_status(question_message)
    return if question_message.additional_attributes['mercadolibre_question_status'] == question['status']

    attributes = question_message.additional_attributes.merge('mercadolibre_question_status' => question['status'])
    question_message.update!(additional_attributes: attributes)
  end

  # Answered on MercadoLibre without going through Chatwoot: mirror it as an outgoing echo.
  def external_answer?(question_message)
    question['status'] == 'ANSWERED' && question.dig('answer', 'text').present? &&
      !question_message.additional_attributes['mercadolibre_answered']
  end

  def import_external_answer(question_message)
    question_message.conversation.messages.create!(
      account_id: channel.account_id,
      inbox_id: channel.inbox.id,
      message_type: :outgoing,
      status: :delivered,
      content: question.dig('answer', 'text'),
      source_id: "a-#{question['id']}",
      content_attributes: { external_echo: true }
    )
    question_message.update!(additional_attributes: question_message.additional_attributes.merge('mercadolibre_answered' => true))
  end

  def contact_inbox
    @contact_inbox ||= contact_inbox_for(buyer_id)
  end

  # The listing context (price, stock, shipping) changes over time, so it is refreshed on every new question.
  # Bots must quote prices only from these attributes.
  def conversation
    @conversation ||= begin
      context = item_attributes
      conversation = find_or_create_conversation(contact_inbox, 'item_id', question['item_id']) { context }
      conversation.update!(additional_attributes: conversation.additional_attributes.merge(context.stringify_keys)) if context.present?
      conversation
    end
  end

  def item_attributes
    item = channel.client.item(question['item_id'])
    {
      item_title: item['title'], item_permalink: item['permalink'], item_thumbnail: item['secure_thumbnail'],
      item_price: item['price'], item_currency: item['currency_id'], item_status: item['status'],
      item_listing_type: item['listing_type_id'], item_available_quantity: item['available_quantity'],
      item_seller_sku: seller_sku(item), item_logistic_type: item.dig('shipping', 'logistic_type'),
      item_free_shipping: item.dig('shipping', 'free_shipping'), item_variations: variations(item),
      item_refreshed_at: Time.current.iso8601
    }
  rescue Mercadolibre::Client::ApiError
    {}
  end

  def variations(item)
    Array(item['variations']).first(MAX_VARIATIONS).map do |variation|
      {
        id: variation['id'], price: variation['price'], available_quantity: variation['available_quantity'],
        seller_sku: seller_sku(variation),
        attributes: Array(variation['attribute_combinations']).to_h { |attribute| [attribute['name'], attribute['value_name']] }
      }
    end
  end

  # The SKU lives in the SELLER_SKU attribute; older listings only carry seller_custom_field.
  def seller_sku(listing)
    sku = Array(listing['attributes']).find { |attribute| attribute['id'] == 'SELLER_SKU' }&.dig('value_name')
    sku.presence || listing['seller_custom_field']
  end
end
