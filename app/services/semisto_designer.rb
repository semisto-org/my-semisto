# Le Semisto Designer (designer.semisto.org) — l'atelier en ligne où Semisto
# cartographie les terrains et dessine les jardins-forêts. Depuis le
# 2026-10-07 (demande Michael), un projet design y renvoie par l'outil
# « Semisto Designer » : on colle l'URL d'une carte, la tuile montre la même
# carte que la liste « Mes cartes » du Designer.
#
# Les cartes sont privées. Terranova les lit par le serveur MCP du Designer,
# avec un jeton d'accès personnel (`sdp_…`, Compte › IA › jetons, en lecture)
# posé dans `SEMISTO_DESIGNER_TOKEN` : il voit ce que voit son propriétaire.
# Sans jeton, la tuile reste un lien vers la carte.
module SemistoDesigner
  DEFAULT_URL = "https://designer.semisto.org".freeze
  # Le Designer s'appelle « Semisto Terranova » depuis le 2026-10-16, à
  # terranova.semisto.org ; l'ancienne adresse répond toujours. Une carte
  # collée depuis l'une ou l'autre est la même carte.
  HOSTS = %w[terranova.semisto.org designer.semisto.org].freeze
  # 2026-11-17 : les heures des projets de design se pointent ici (callout de
  # la modale « Nouveau timesheet »).
  TIME_ENTRIES_URL = "https://terranova.semisto.org/time_entries".freeze

  class Error < StandardError; end

  def self.base_url = ENV.fetch("SEMISTO_DESIGNER_URL", DEFAULT_URL).to_s.chomp("/")
  def self.token = ENV["SEMISTO_DESIGNER_TOKEN"].presence
  def self.configured? = token.present?

  # « https://terranova.semisto.org/maps/14 » (et ses sous-pages) → 14. Une URL
  # d'un autre site, ou sans numéro de carte, → nil.
  def self.map_id_from(url)
    uri = URI.parse(url.to_s.strip)
    hotes = [ URI.parse(base_url).host, *HOSTS ].compact.map(&:downcase)
    return nil unless uri.is_a?(URI::HTTP) && hotes.include?(uri.host.to_s.downcase)

    uri.path.to_s[%r{\A/maps/(\d+)(?:/|\z)}, 1]&.to_i
  rescue URI::InvalidURIError
    nil
  end
end
