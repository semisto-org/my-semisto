# The hub's team in Semisto Terranova (`Terranova::Discussions`): the key its
# staff gave, kept encrypted and never shown again.
class TerranovaLink < ApplicationRecord
  belongs_to :hub
  scope_regime :hub
  belongs_to :connected_by, class_name: "User", optional: true

  validates :hub_id, uniqueness: true
  validates :key_ciphertext, :team_name, presence: true

  # Asks Terranova which team the key opens before keeping it: a mistyped key
  # never replaces one that works. Raises `Terranova::Error`.
  def self.connect!(hub:, key:, by:)
    key = key.to_s.strip
    team = Terranova::Discussions.new(key).team
    link = find_or_initialize_by(hub: hub)
    link.update!(key: key, team_name: team.fetch("name"), connected_by: by)
    link
  end

  def key=(value)
    self.key_ciphertext = Terranova::Vault.encrypt(value)
  end

  def key = Terranova::Vault.decrypt(key_ciphertext)

  # Terranova keeps the digest of the key only, and signs with it.
  def signed?(mark, text)
    return false if key.blank?

    ActiveSupport::SecurityUtils.secure_compare(OpenSSL::HMAC.hexdigest("SHA256", OpenSSL::Digest::SHA256.hexdigest(key), text), mark)
  end

  def discussions(side: "team") = Terranova::Discussions.new(key, side: side)
end
