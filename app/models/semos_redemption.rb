# UN BON SEMOS (epic #826 phase 7, D21, P33, ISC-1607).
#
# Ce qu'un membre a acheté à un pôle en Semos : il le présente (son code) au
# pôle, qui le marque remis. L'achat lui-même est l'écriture `purchase` du
# registre (`entry`) ; le bon dit ce qu'elle a payé, en recopiant le titre et le
# prix du débouché pour survivre à sa retouche.
#
#   pending   — payé, pas encore remis ;
#   honored   — remis par le pôle (aucun mouvement de Semos : le pôle les a
#               déjà encaissés, la fin de mois les détruit — D27) ;
#   cancelled — annulé avant remise : l'achat est contre-passé, le stock rendu.
class SemosRedemption < ApplicationRecord
  STATUSES = %w[pending honored cancelled].freeze
  CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".chars.freeze # sans 0/O, 1/I

  belongs_to :hub
  scope_regime :hub
  belongs_to :outlet, class_name: "SemosOutlet"
  belongs_to :member
  belongs_to :account, class_name: "SemosAccount"
  belongs_to :entry, class_name: "SemosEntry", optional: true
  belongs_to :honored_by, class_name: "User", optional: true
  belongs_to :cancelled_by, class_name: "User", optional: true
  # 2026-10-28 — les codes promo d'un bon « visite », un par unité.
  has_many :promo_codes, dependent: :restrict_with_error

  validates :status, inclusion: { in: STATUSES }
  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :code, :title, presence: true

  before_validation { self.code ||= self.class.generate_code }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :pending, -> { where(status: "pending") }

  def self.generate_code
    loop do
      code = Array.new(6) { CODE_ALPHABET.sample(random: SecureRandom) }.join
      return code unless exists?(code: code)
    end
  end

  def pending? = status == "pending"
  def honored? = status == "honored"
  def cancelled? = status == "cancelled"
end
