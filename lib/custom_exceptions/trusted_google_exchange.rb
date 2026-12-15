class CustomExceptions::TrustedGoogleExchange < StandardError
  attr_reader :code, :http_status

  def initialize(code, message, http_status)
    super(message)
    @code = code
    @http_status = http_status
  end

  def to_hash
    { error: { code: code, message: message } }
  end
end
