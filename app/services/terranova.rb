# Semisto Terranova, where the maps and their discussions live. My Semisto
# shows them and passes on what is written there: nothing is copied here, and
# Terranova decides at each request what a member may read and write.
module Terranova
  # `code`: unreachable, invalid_key, not_found, or one of `Discussions::REFUSALS`.
  # `reason`: what Terranova says of it to the member, in their language.
  class Error < StandardError
    attr_reader :code, :reason

    def initialize(code, reason = nil)
      @code = code
      @reason = reason
      super(code)
    end
  end

  # The key is encrypted with one derived from the app's secret.
  module Vault
    module_function

    def encrypt(value) = encryptor.encrypt_and_sign(value)

    def decrypt(value)
      encryptor.decrypt_and_verify(value)
    rescue ActiveSupport::MessageEncryptor::InvalidMessage
      nil
    end

    def encryptor
      @encryptor ||= ActiveSupport::MessageEncryptor.new(
        Rails.application.key_generator.generate_key("terranova/hub_link", ActiveSupport::MessageEncryptor.key_len),
        cipher: "aes-256-gcm"
      )
    end
  end

  # The pipe, replaced by a double in tests: no test ever calls Terranova.
  mattr_accessor :transport, default: nil
  def self.http = transport || Transport.new
  def self.base_url = SemistoDesigner.base_url
end
