class Mercadolibre::SendOnMercadolibreService < Base::SendOnChannelService
  ANSWER_MAX_LENGTH = 2000
  POST_SALE_MAX_LENGTH = 350

  private

  def channel_class
    Channel::Mercadolibre
  end

  def perform_reply
    source_id = channel.pre_sale? ? answer_question : send_post_sale_message
    message.update!(source_id: source_id)
    Messages::StatusUpdateService.new(message, 'delivered').perform
  rescue StandardError => e
    Rails.logger.error "Failed to send MercadoLibre message #{message.id}: #{e.message}"
    Messages::StatusUpdateService.new(message, 'failed', e.message).perform
  end

  # Every question accepts a single answer, so an answer must quote the pending question it answers.
  # Without that lock a second reply (from an agent or a bot) could silently land on another question.
  def answer_question
    raise 'MercadoLibre questions do not accept attachments.' if message.attachments.any?
    raise "MercadoLibre answers are limited to #{ANSWER_MAX_LENGTH} characters." if message.outgoing_content.to_s.length > ANSWER_MAX_LENGTH

    question_message = quoted_question

    question_id = question_message.additional_attributes['mercadolibre_question_id']
    # Flag it before calling the API so the answer notification is not imported back as an echo
    mark_answered(question_message, true)
    begin
      channel.client.answer(question_id, message.outgoing_content)
    rescue StandardError
      mark_answered(question_message, false)
      raise
    end
    "a-#{question_id}"
  end

  def quoted_question
    quoted_source_id = message.content_attributes['in_reply_to_external_id']
    raise 'Reply to the MercadoLibre question you are answering: each answer must quote one pending question.' if quoted_source_id.blank?

    question_message = conversation.messages.incoming.find_by(source_id: quoted_source_id)
    raise 'The quoted message is not a MercadoLibre question.' if question_message&.additional_attributes&.dig('mercadolibre_question_id').blank?
    raise 'That MercadoLibre question was already answered.' if question_message.additional_attributes['mercadolibre_answered']

    status = question_message.additional_attributes['mercadolibre_question_status']
    raise "That MercadoLibre question can no longer be answered (#{status})." if Mercadolibre::QuestionService::CLOSED_STATUSES.include?(status)

    question_message
  end

  def mark_answered(question_message, answered)
    question_message.update!(additional_attributes: question_message.additional_attributes.merge('mercadolibre_answered' => answered))
  end

  def send_post_sale_message
    text = message.outgoing_content.to_s
    raise "MercadoLibre post-sale messages are limited to #{POST_SALE_MAX_LENGTH} characters." if text.length > POST_SALE_MAX_LENGTH

    response = channel.client.send_message(
      pack_id: conversation.additional_attributes['pack_id'],
      seller_id: channel.seller_id,
      to_user_id: conversation.additional_attributes['mercadolibre_reply_to'],
      text: text,
      attachments: upload_attachments
    )
    response['id'] || response.dig('messages', 0, 'id')
  end

  def upload_attachments
    message.attachments.map do |attachment|
      attachment.file.open { |file| channel.client.upload_attachment(file, site_id: channel.site_id) }
    end
  end
end
