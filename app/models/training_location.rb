# Phase 6b.2a — référentiel hub-scopé : un lieu de formation du hub (nom, adresse,
# notes). Legacy `academy_training_location` → `TrainingLocation`. Patron Tag/Pole :
# donnée hub-scopée pure (belongs_to :hub + scope_regime :hub, ISC-204), refuse la
# création sans hub. PAS un recordable : un référentiel n'est pas du contenu de
# projet (le lien activité↔lieu reste ouvert — cf. note de PR).
class TrainingLocation < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204

  # Phase 6b.2 — activités (projets kind: academy) qui se déroulent en ce lieu. FK
  # nullable ; supprimer un lieu ne bloque pas : il se détache des activités (nullify).
  has_many :projects, dependent: :nullify
  has_many :experience_slots, dependent: :nullify

  # The photos and their captions, the cover first (Michael, 2026-12-30).
  has_many :photos, -> { order(:position, :id) }, class_name: "TrainingLocationPhoto",
                                                  inverse_of: :training_location, dependent: :destroy

  # What a venue offers: true, false, or nil when nobody wrote it down yet.
  FACTS = %i[has_room has_forest_garden has_accommodation has_kitchen has_public_transport].freeze

  # Ce que l'écran (ligne inline + fiche enrichie) et l'API laissent écrire — une
  # seule liste, deux portes.
  EDITABLE_ATTRIBUTES = [
    :name, :address, :description, :capacity, :has_accommodation,
    :latitude, :longitude, :location_type, :country, :website_url, :photo_gallery,
    :has_room, :has_forest_garden, :has_kitchen, :has_public_transport,
    :room_details, :forest_garden_details, :accommodation_details, :kitchen_details,
    :public_transport_details, :pricing, :booking_contact,
    { compatible_training_type_ids: [] }
  ].freeze

  # Durcissement : le site du lieu est une adresse http(s) (cf. UrlWeb) ; une
  # saisie sans schéma reçoit https://, une ligne ancienne ne bloque rien.
  include UrlWeb
  url_web :website_url

  validates :name, presence: true, uniqueness: { scope: :hub_id, case_sensitive: false }
  validates :capacity, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  # Des coordonnées WGS84 : un nombre décimal signé (la colonne décimale
  # changerait « abc » en 0 et couperait « 50,4 » à 50 ; la validation lit la
  # valeur saisie, avant conversion).
  validates :latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 }, allow_nil: true, if: :will_save_change_to_latitude?
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }, allow_nil: true, if: :will_save_change_to_longitude?
  # Un type ajouté aux types adaptés est un type du hub ; un id resté d'un type
  # supprimé depuis ne bloque pas l'enregistrement.
  validate :types_compatibles_du_hub, if: :will_save_change_to_compatible_training_type_ids?

  # ── Enrichissement (parité legacy academy_training_locations) ────────────────
  # Galerie : liste de chaînes (texte multi-lignes en entrée) ; types compatibles : ids.
  def photo_gallery = Array(self[:photo_gallery]).compact
  def photo_gallery=(value)
    lines = value.is_a?(String) ? value.split(/\r?\n/) : Array(value)
    self[:photo_gallery] = lines.map { |l| l.to_s.strip }.reject(&:blank?)
  end

  def compatible_training_type_ids = Array(self[:compatible_training_type_ids]).map(&:to_i)
  def compatible_training_type_ids=(value)
    self[:compatible_training_type_ids] = Array(value).reject(&:blank?).map(&:to_i).uniq
  end

  # Types d'activité du hub adaptés à ce lieu (résolus, isolation hub garantie).
  def compatible_training_types = hub.training_types.where(id: compatible_training_type_ids)

  def coordinates? = latitude.present? && longitude.present?

  # ── On the map ─────────────────────────────────────────────────────────────
  # The point follows the address by itself: a changed address drops the old
  # point, and the job finds the new one. A point sent with the address, dragged
  # by hand, always wins. Nothing here ever blocks saving.
  scope :to_place, -> { where.not(address: "").where("latitude IS NULL OR longitude IS NULL") }

  before_validation { self.address = address.to_s.squish }
  before_save :forget_the_old_point, if: -> { persisted? && will_save_change_to_address? }
  after_commit :place_later, on: %i[create update], if: -> { saved_change_to_address? && address.present? && !coordinates? }

  # The full address, then only its town when the street is unknown.
  # → [latitude, longitude] or nil.
  def self.locate(address, pause: CityGeocoder.pause)
    point = CityGeocoder.call(address)
    town = address.to_s[TOWN]&.strip
    return point if point || town.blank? || town == address.to_s.strip

    sleep pause if pause.positive?
    CityGeocoder.call(town)
  end

  # « 5530 Yvoir » in « Rue des Tilleuls 1, 5530 Yvoir, Belgique ».
  TOWN = /\b(?:[A-Z]{1,2}-)?\d{4,5}\s+[[:alpha:]][^,\d(]*/

  # The town alone, as the cards say it: after the postcode, otherwise the last
  # part of the address that is not a country.
  def town
    found = address[TOWN]&.sub(/\A\S+\s+(?:[A-Z]{2}\s+)?/, "")
    found ||= address.split(",").map(&:strip).reject { |part| part.blank? || COUNTRIES.include?(part.downcase) }.last if address.include?(",")
    found&.strip.presence
  end

  COUNTRIES = %w[belgique belgium belgië france pays-bas nederland luxembourg allemagne suisse].freeze

  private

  def forget_the_old_point
    self.latitude = self.longitude = nil unless will_save_change_to_latitude? || will_save_change_to_longitude?
  end

  def place_later = VenueGeocodeJob.perform_later(hub_id, id)

  def types_compatibles_du_hub
    ajoutes = compatible_training_type_ids - Array(compatible_training_type_ids_in_database).map(&:to_i)
    return if ajoutes.empty? || hub.nil?
    return if hub.training_types.where(id: ajoutes).count == ajoutes.size

    errors.add(:compatible_training_type_ids, :foreign)
  end
end
