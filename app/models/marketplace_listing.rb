# 2026-10-28 — UNE ANNONCE DE LA MARKETPLACE DES MEMBRES (Michael).
#
# Un membre propose aux autres membres de son hub ce qu'il produit, sait faire
# ou prête, TOUJOURS en lien avec le jardin-forêt : un pot de confiture de
# cornouilles, un figuier greffé, une initiation à la multiplication, un peer
# review de design, un taille-haie à louer à la journée.
#
# LE PRIX (au moins l'un des deux) :
#   - `price_semos_cents` : en centi-Semos (0,5 Semos = 50), payé de membre à
#     membre par un transfert Semos ordinaire (#1562) quand l'acheteur a reçu ;
#   - `donation_cents` : un don en euros à SEMISTO (jamais au vendeur), payé en
#     ligne.
# Une location se paie toujours PAR JOURNÉE : son unité est imposée.
#
# LA QUANTITÉ : `stock` (10 pots) ou vide = illimitée (un service).
# LE LIEU : `pickup` (retrait à `location`, une commune) ou `online` (visio).
#
# LA MODÉRATION : l'annonce est visible dès sa publication, avec la mention
# « pas encore validée » tant que `validated_at` est vide. Un modérateur
# (`MarketplaceModerator`, ou un admin du hub) la confirme (badge « Validée »,
# 0,1 Semos à l'auteur, `MarketplaceReward`) ou la retire avec un motif envoyé
# à l'auteur. Le badge tient aux corrections, sauf du titre ou du type : elle
# repasse alors en relecture (sauf corrigée par un admin, `edited_by_admin`).
#
#   published — en ligne sur la marketplace ;
#   archived  — retirée par son auteur (elle reste lisible par lui) ;
#   withdrawn — retirée par la modération (l'auteur lit le motif, corrige et
#               peut la remettre en ligne, sans badge).
class MarketplaceListing < ApplicationRecord
  include AccentInsensitive
  KINDS = %w[product service rental].freeze
  LOCATION_KINDS = %w[pickup online].freeze
  STATUSES = %w[published archived withdrawn].freeze
  MAX_PHOTOS = 5
  PHOTO_TYPES = %w[image/jpeg image/png image/webp image/heic image/heif].freeze
  MAX_PHOTO_BYTES = 10.megabytes
  EDITABLE_ATTRIBUTES = %i[kind title description price_semos donation_euros unit stock
                           unlimited location_kind location forest_garden_pledge].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :member
  belongs_to :validated_by, class_name: "Member", optional: true
  belongs_to :withdrawn_by, class_name: "Member", optional: true
  has_one :reward, class_name: "MarketplaceReward", dependent: :restrict_with_error
  has_many :orders, class_name: "MarketplaceOrder", dependent: :restrict_with_error, inverse_of: :listing

  has_rich_text :description
  has_many_attached :photos

  # La promesse de l'auteur, cochée à chaque publication : rien ne se stocke,
  # le modérateur juge ensuite (cours de djembé, psychanalyse, enceinte de
  # douche : non).
  attribute :forest_garden_pledge, :boolean
  attribute :unlimited, :boolean

  # Un admin du hub corrige l'annonce d'un autre membre : il relit en même temps
  # qu'il écrit, donc le badge tient, et il ne promet rien à la place de l'auteur.
  attr_accessor :edited_by_admin

  normalizes :title, with: ->(v) { v.to_s.squish }
  normalizes :unit, :location, with: ->(v) { v.to_s.squish.presence }

  validates :kind, inclusion: { in: KINDS }
  validates :location_kind, inclusion: { in: LOCATION_KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :title, presence: true, length: { maximum: 120 }
  validates :unit, length: { maximum: 40 }
  validates :location, length: { maximum: 80 }
  validates :location, presence: true, if: -> { location_kind == "pickup" }
  validates :price_semos_cents, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :donation_cents, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :stock, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :forest_garden_pledge, acceptance: { accept: true, allow_nil: false }, if: :pledge_required?
  validates :withdrawal_reason, presence: true, length: { maximum: 2000 }, if: :withdrawn?
  validate :a_price
  validate :member_of_the_hub
  validate :photos_are_images

  before_validation :apply_kind_rules
  before_save :back_to_review, if: -> { persisted? && validated? && !edited_by_admin && (will_save_change_to_title? || will_save_change_to_kind?) }
  before_save { self.published_at ||= Time.current if status == "published" }

  scope :published, -> { where(status: "published") }
  scope :awaiting_review, -> { published.where(validated_at: nil) }
  scope :newest_first, -> { order(published_at: :desc, id: :desc) }
  scope :of_kind, ->(kind) { KINDS.include?(kind.to_s) ? where(kind: kind) : all }

  # 2026-10-29 — la recherche de la marketplace : chaque mot doit se trouver
  # dans le titre, la description, la commune ou le nom de l'auteur (accents et
  # casse ignorés).
  SEARCH_FIELDS = [
    "marketplace_listings.title", "COALESCE(marketplace_listings.location, '')",
    "(SELECT COALESCE(m.name, '') FROM members m WHERE m.id = marketplace_listings.member_id)",
    "COALESCE((SELECT regexp_replace(rt.body, '<[^>]*>', ' ', 'g') FROM action_text_rich_texts rt " \
    "WHERE rt.record_type = 'MarketplaceListing' AND rt.record_id = marketplace_listings.id AND rt.name = 'description'), '')"
  ].freeze
  scope :matching, ->(query) {
    query.to_s.split.uniq.first(8).reduce(all) { |scope, word| scope.where(*ilike_unaccent(SEARCH_FIELDS, word)) }
  }
  # Le mode de paiement proposé : « semos » ou « donation ».
  scope :payable_with, ->(kind) {
    case kind.to_s
    when "semos" then where.not(price_semos_cents: nil)
    when "donation" then where.not(donation_cents: nil)
    else all
    end
  }

  # Les hubs où ce membre adhère : il y lit la marketplace et y publie.
  def self.hubs_for(member)
    Hub.where(id: member.member_enrollments.select(:hub_id)).order(:name)
  end

  def self.visible_to(member)
    where(hub_id: hubs_for(member).select(:id))
  end

  def published? = status == "published"
  def archived? = status == "archived"
  def withdrawn? = status == "withdrawn"
  def validated? = validated_at.present?
  def rental? = kind == "rental"
  def online? = location_kind == "online"
  def unlimited_stock? = stock.nil?
  def authored_by?(someone) = someone.present? && member_id == someone.id

  # Le formulaire saisit « 0,5 » Semos et « 20 » euros.
  def price_semos = price_semos_cents && Semos.amount(price_semos_cents)
  def price_semos=(value)
    self.price_semos_cents = parse_hundredths(value)
  end
  def donation_euros = donation_cents && Semos.amount(donation_cents)
  def donation_euros=(value)
    self.donation_cents = parse_hundredths(value)
  end

  # Le modérateur confirme l'annonce : badge, puis récompense de l'auteur (une
  # fois par annonce, sous le plafond mensuel). Jamais sa propre annonce.
  def validate_by!(moderator)
    raise ArgumentError, "own listing" if authored_by?(moderator)
    transaction do
      update!(validated_at: Time.current, validated_by: moderator)
      MarketplaceReward.grant_for!(self)
    end
  end

  # Le modérateur la retire, avec un motif que l'auteur reçoit par email.
  def withdraw_by!(moderator, reason)
    update!(status: "withdrawn", withdrawn_at: Time.current, withdrawn_by: moderator,
            withdrawal_reason: reason.to_s.strip, validated_at: nil, validated_by: nil)
    MarketplaceMailer.withdrawn(self).deliver_later
  end

  # La case « quantité illimitée » vide le stock.
  def unlimited = super.nil? ? (persisted? && stock.nil?) : super

  private

  def apply_kind_rules
    self.unit = nil if rental? # toujours « la journée »
    self.location = nil if online?
    self.stock = nil if unlimited
  end

  def back_to_review
    self.validated_at = nil
    self.validated_by = nil
  end

  def pledge_required?
    return false if edited_by_admin
    new_record? || will_save_change_to_title? || will_save_change_to_kind?
  end

  def parse_hundredths(value)
    text = value.to_s.strip.tr(",", ".")
    return nil if text.blank?
    return -1 unless text.match?(/\A\d+(\.\d{1,2})?\z/)
    (BigDecimal(text) * 100).to_i
  end

  def a_price
    return if price_semos_cents.present? || donation_cents.present?
    errors.add(:base, :price_missing)
  end

  def member_of_the_hub
    return unless hub && member
    errors.add(:hub_id, :invalid) unless self.class.hubs_for(member).exists?(id: hub_id)
  end

  def photos_are_images
    errors.add(:photos, :too_many, count: MAX_PHOTOS) if photos.size > MAX_PHOTOS
    photos.each do |photo|
      blob = photo.blob
      errors.add(:photos, :not_an_image) unless PHOTO_TYPES.include?(blob.content_type)
      errors.add(:photos, :too_big) if blob.byte_size > MAX_PHOTO_BYTES
    end
  end
end
