require "digest"

# Le code d'autorisation OAuth du MCP (cf. la migration qui crée la table) :
# né du consentement, échangé UNE fois contre un `ApiToken`, mort en dix minutes.
# Seule son empreinte est stockée, comme pour les jetons.
class OauthAuthorizationCode < ApplicationRecord
  belongs_to :user
  belongs_to :hub
  scope_regime :hub

  TTL = 10.minutes

  attr_reader :raw_code

  before_validation :generate_code, on: :create

  validates :client_id, :redirect_uri, :code_challenge, presence: true

  def self.digest(raw) = Digest::SHA256.hexdigest(raw.to_s)

  def self.find_by_raw(raw)
    return nil if raw.blank?
    find_by(code_digest: digest(raw))
  end

  def expired? = expires_at <= Time.current

  # PKCE S256 (RFC 7636 §4.6) : BASE64URL(SHA256(verifier)) == challenge.
  def verifier_matches?(verifier)
    return false if verifier.blank?
    computed = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier.to_s), padding: false)
    ActiveSupport::SecurityUtils.secure_compare(computed, code_challenge)
  end

  # L'usage unique est tenu par la BASE : deux échanges simultanés du même code
  # ne peuvent pas réussir tous les deux.
  def redeem!
    self.class.where(id: id, used_at: nil).update_all(used_at: Time.current, updated_at: Time.current) == 1
  end

  private

  def generate_code
    return if code_digest.present?
    @raw_code = SecureRandom.urlsafe_base64(32)
    self.code_digest = self.class.digest(@raw_code)
    self.expires_at ||= TTL.from_now
  end
end
