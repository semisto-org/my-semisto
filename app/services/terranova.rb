# Semisto Terranova, where the maps and their discussions live. My Semisto only
# shows them: nothing said on a map is copied here, and Terranova decides at each
# request what a member may read.
module Terranova
  # `code`: unreachable, invalid_key, unknown_member, several_members, not_found.
  class Error < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super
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
