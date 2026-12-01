# ISC-1564→1566 — un « lien utile » d'un type de réunion.
#
# Le dossier partagé du Design Morning, le tableau de suivi du Semisto Day : ce
# qu'on ouvre à CHAQUE édition. Il est posé une fois sur le TYPE, dans les
# Réglages du hub, et la fiche de chaque réunion de ce type le montre. Pas
# d'interrupteur (décision Michael, 2026-09-29) : zéro lien, pas de section ;
# un lien, la section apparaît.
#
# Deux formes d'adresse, et pas une de plus :
#   · une adresse complète en http(s)://, avec un hôte ;
#   · un chemin interne à Terranova, qui commence par UN seul « / ».
# Tout le reste est refusé À LA SAISIE — `javascript:`, `data:`, `vbscript:`,
# `mailto:`, un « foo/bar » relatif, et surtout le `//hote` à protocole
# implicite, qui ressemble à un chemin et sort pourtant du site. Refuser au
# modèle plutôt qu'au rendu : l'API écrit par ici aussi, et une adresse qui ne
# peut pas être enregistrée n'a pas à être désamorcée à chaque affichage.
class MeetingTypeLink < ApplicationRecord
  belongs_to :meeting_type
  scope_regime :hub, via: :meeting_type

  LABEL_MAX = 120
  URL_MAX = 2000

  # Un chemin interne : un « / », puis tout sauf un second « / » ou un « \ »
  # (les navigateurs lisent « /\hote » comme « //hote »), sans espace ni
  # caractère de contrôle.
  INTERNAL_PATH = %r{\A/(?![/\\])[^\s\p{Cc}]*\z}

  normalizes :label, with: ->(v) { v.to_s.squish }
  normalizes :url, with: ->(v) { v.to_s.strip }

  validates :label, presence: true, length: { maximum: LABEL_MAX }
  validates :url, presence: true, length: { maximum: URL_MAX }
  validate :url_must_be_http_or_internal_path

  before_create :append_at_the_end

  scope :ordered, -> { order(:position, :id) }

  # Le hub, pour l'isolation : celui du type. Un lien n'en porte pas d'autre.
  delegate :hub, to: :meeting_type

  def self.acceptable_url?(url)
    url = url.to_s.strip
    return false if url.empty? || url.match?(/[\s\p{Cc}]/)
    return true if url.match?(INTERNAL_PATH)

    uri = URI.parse(url)
    %w[http https].include?(uri.scheme&.downcase) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  # Interne ou externe — ce qui décide du même onglet ou d'un nouveau. Un chemin
  # est interne par construction ; une adresse complète l'est si son hôte est
  # le nôtre (même liste que `ChatFormattingHelper#hotes_du_hub` : l'hôte
  # canonique, celui des URL générées, et celui de la requête quand il y en a
  # une — la fiche se rend aussi hors requête, en diffusion Turbo).
  def internal?(request_host = nil)
    return true if url.start_with?("/")

    host = URI.parse(url).host.to_s.downcase.delete_prefix("www.")
    self.class.own_hosts(request_host).include?(host)
  rescue URI::InvalidURIError
    false
  end

  def self.own_hosts(request_host = nil)
    [
      ENV["CANONICAL_HOST"],
      *Adresse.hotes, # étape 8 — un lien d'avant la bascule reste interne
      Rails.application.routes.default_url_options[:host],
      ActionMailer::Base.default_url_options[:host],
      request_host
    ].compact_blank.map { |h| h.to_s.downcase.delete_prefix("www.") }.uniq
  end

  # Monter ou descendre d'un cran, en échangeant sa place avec le voisin. Les
  # positions sont renumérotées 0..n au passage : une liste dont deux lignes
  # partageaient la même position (import, course) se remet d'aplomb au premier
  # geste au lieu de refuser de bouger.
  def move!(direction)
    step = { "up" => -1, "down" => 1 }[direction.to_s]
    siblings = meeting_type.links.ordered.to_a
    index = siblings.index(self)
    return false if step.nil? || index.nil?

    target = index + step
    return false if target.negative? || target >= siblings.size

    siblings[index], siblings[target] = siblings[target], siblings[index]
    self.class.transaction do
      siblings.each_with_index { |link, i| link.update_columns(position: i) unless link.position == i }
    end
    true
  end

  private

  def url_must_be_http_or_internal_path
    return if url.blank?

    errors.add(:url, :invalid_link) unless self.class.acceptable_url?(url)
  end

  def append_at_the_end
    return unless meeting_type

    last = meeting_type.links.maximum(:position)
    self.position = last.nil? ? 0 : last + 1
  end
end
