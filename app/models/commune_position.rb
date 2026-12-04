# 2026-12 (Michael) — « au niveau de la commune » : la position que la carte de
# l'annuaire montre pour un membre est celle de sa COMMUNE, calculée depuis le
# seul NOM de la commune (le dernier morceau de sa ville), jamais depuis ses
# coordonnées à lui. Un membre seul dans sa commune, ou deux membres dont l'un
# saurait l'autre, ne révèlent donc rien de plus que le nom de la commune,
# déjà affiché.
#
# Le géocodage (Nominatim, `CityGeocoder`) n'a lieu que dans le flux qui
# géocode déjà les membres : l'enregistrement de Mon Profil et la passe de nuit
# (`MemberGeocodeJob`). Une page vue ne fait que LIRE cette table : aucun appel
# sortant. Une commune que Nominatim ne trouve pas garde une ligne sans
# coordonnées (la passe de nuit la réessaie) et n'a pas d'épingle.
class CommunePosition < ApplicationRecord
  # Décimales gardées sur la carte : 0,01° ≈ 1,1 km en latitude, ~700 m en
  # longitude sous nos latitudes. Le point est déjà celui de la commune ; on
  # n'expose pas plus fin.
  PRECISION = 2

  validates :key, presence: true, uniqueness: true
  validates :name, presence: true

  scope :located, -> { where.not(latitude: nil).where.not(longitude: nil) }
  scope :needing_geocode, -> { where(latitude: nil).or(where(longitude: nil)) }

  # La commune d'une ville : son dernier morceau (« Les 4 Sources, Yvoir » →
  # « Yvoir »). La seule définition ; `MySemistoHelper#my_semisto_commune` y renvoie.
  def self.commune_of(city)
    city.to_s.split(",").map(&:strip).reject(&:blank?).last
  end

  # La clé d'une commune : casse et accents ignorés (« namur » = « Namur »).
  def self.key_of(commune)
    commune.present? ? I18n.transliterate(commune.to_s.squish).downcase : nil
  end

  def self.key_for_city(city) = key_of(commune_of(city))

  # { key => [lat, lng] arrondis } pour les villes données, en une requête,
  # sans jamais géocoder. Une commune inconnue ou introuvable n'y figure pas.
  def self.points_for_cities(cities)
    keys = cities.filter_map { key_for_city(_1) }.uniq
    return {} if keys.empty?

    located.where(key: keys).pluck(:key, :latitude, :longitude).to_h { |k, lat, lng| [ k, [ lat.to_f.round(PRECISION), lng.to_f.round(PRECISION) ] ] }
  end

  def self.point_for_city(city) = points_for_cities([ city ])[key_for_city(city)]

  # Géocode la commune de `city` si on ne la connaît pas encore (ou si
  # Nominatim ne l'avait pas trouvée). Appelé UNIQUEMENT par le flux de
  # géocodage des membres, jamais par une page vue.
  def self.ensure_for_city!(city)
    commune = commune_of(city)
    key = key_of(commune)
    return if key.nil?

    row = find_or_initialize_by(key: key)
    return row if row.persisted? && row.latitude.present? && row.longitude.present?

    row.name = commune
    row.latitude, row.longitude = CityGeocoder.call(commune)
    row.geocoded_at = Time.current
    row.save!
    row
  rescue ActiveRecord::RecordNotUnique
    find_by(key: key)
  end
end
