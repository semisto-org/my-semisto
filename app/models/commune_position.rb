# 2026-12 (Michael) : « au niveau de la commune » : la position que la carte de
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

  # Un point connu se rafraîchit au bout de ce délai (passe de nuit).
  REFRESH_AFTER = 90.days

  scope :located, -> { where.not(latitude: nil).where.not(longitude: nil) }
  # À (re)géocoder : jamais trouvée, ou trouvée il y a longtemps.
  scope :needing_geocode, -> { where(latitude: nil).or(where(longitude: nil)).or(where(geocoded_at: ...REFRESH_AFTER.ago)).or(where(geocoded_at: nil)) }

  # Ce qui suit la commune sans en être une : un pays, ou un code postal seul.
  COUNTRIES = %w[belgique belgium belgie be france fr luxembourg lu nederland netherlands pays-bas nl
                 deutschland germany allemagne de suisse schweiz switzerland svizzera ch].freeze
  POSTCODE = /\A(?:[a-z]{1,2}[- ]?)?\d{4,5}\z/i

  # La commune d'une ville : son dernier morceau (« Les 4 Sources, Yvoir » →
  # « Yvoir »), en sautant un pays ou un code postal final (« Namur,
  # Belgique », « Namur, 5000 ») et le code postal collé devant ou derrière
  # (« 5000 Namur », « Namur 5000 »).
  # La seule définition ; `MySemistoHelper#my_semisto_municipality` y renvoie.
  def self.municipality_of(city)
    chunks = city.to_s.split(",").map(&:strip).reject(&:blank?)
    chunks.pop while chunks.size > 1 && (COUNTRIES.include?(I18n.transliterate(chunks.last).downcase) || chunks.last.match?(POSTCODE))
    municipality = chunks.last
    return municipality if municipality.nil?

    without_code = municipality.sub(/\A(?:[a-z]{1,2}[- ]?)?\d{4,5}\s+/i, "").sub(/\s+(?:[a-z]{1,2}[- ]?)?\d{4,5}\z/i, "")
    without_code.presence || municipality
  end

  # La clé d'une commune : casse et accents ignorés (« namur » = « Namur »).
  def self.key_of(municipality)
    municipality.present? ? I18n.transliterate(municipality.to_s.squish).downcase : nil
  end

  def self.key_for_city(city) = key_of(municipality_of(city))

  # { key => [lat, lng] arrondis } pour les villes données, en une requête,
  # sans jamais géocoder. Une commune inconnue ou introuvable n'y figure pas.
  def self.points_for_cities(cities)
    keys = cities.filter_map { key_for_city(_1) }.uniq
    return {} if keys.empty?

    located.where(key: keys).pluck(:key, :latitude, :longitude).to_h { |k, lat, lng| [ k, [ lat.to_f.round(PRECISION), lng.to_f.round(PRECISION) ] ] }
  end

  def self.point_for_city(city) = points_for_cities([ city ])[key_for_city(city)]

  # { member_id => [lat, lng] de sa commune } pour ces membres, en une requête,
  # sans jamais géocoder ni se replier sur leurs propres coordonnées : un membre
  # dont la commune n'a pas de point n'y figure pas (pas d'épingle).
  def self.points_for_members(members)
    points = points_for_cities(members.map(&:city))
    members.each_with_object({}) do |m, out|
      point = points[key_for_city(m.city)]
      out[m.id] = point if point
    end
  end

  # Une ville dont la commune n'a pas encore de point (inconnue ou introuvable).
  def self.unknown_city?(city)
    key = key_for_city(city)
    key.present? && !located.exists?(key: key)
  end

  # La passe des communes (MunicipalityGeocodeJob, MemberGeocodeJob) : une requête
  # par CLÉ de commune à (re)géocoder, jamais par membre, avec une pause entre
  # deux. Une commune essayée dans ce passage ne l'est pas une seconde fois,
  # trouvée ou non. Aucune page vue ne l'appelle.
  def self.geocode_pending!(pause: 0)
    up_to_date = where.not(id: needing_geocode.select(:id)).pluck(:key).to_set
    tried = Set.new
    # The communes of the network map too (CRM lot 3): contacts in a list.
    network = Contact.where(id: ContactListEntry.select(:contact_id)).where.not(city: "").distinct.pluck(:city)
    (Member.where.not(city: [ nil, "" ]).distinct.pluck(:city) + network).uniq.each do |city|
      key = key_for_city(city)
      next if key.nil? || up_to_date.include?(key) || tried.include?(key)

      sleep pause if pause.positive? && tried.any?
      tried << key
      geocode!(city)
    end
    tried.size
  end

  # Géocode la commune de `city`, comme lieu habité seulement
  # (`CityGeocoder.settlement`) : une « ville » saisie comme une adresse n'a
  # pas de point, donc pas d'épingle. La requête est la CLÉ normalisée, pas
  # l'orthographe du premier venu.
  def self.geocode!(city)
    municipality = municipality_of(city)
    key = key_of(municipality)
    return if key.nil?

    row = find_or_initialize_by(key: key)
    row.name = municipality if row.name.blank?
    row.latitude, row.longitude = CityGeocoder.settlement(key)
    row.geocoded_at = Time.current
    row.save!
    row
  rescue ActiveRecord::RecordNotUnique
    find_by(key: key)
  end
end
