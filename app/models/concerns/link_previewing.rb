# Les aperçus riches des liens externes d'un message (#1445) — lignes de salon
# et messages directs. Comme Slack : une carte par lien, trois au plus,
# récupérées en job après l'envoi, et l'auteur peut les masquer
# (`link_preview_masque`, qui tient aussi à travers une modification du
# message). Le PREMIER lien a sa colonne (`link_preview_id`) ; les suivants
# retrouvent leur carte par l'URL, dans le cache partagé (`LinkPreview`).
#
# Le modèle qui inclut ce module définit `broadcast_preview` : la rediffusion de
# SA ligne, qui fait arriver la carte en direct dans le fil.
module LinkPreviewing
  extend ActiveSupport::Concern

  LINK = %r{https?://[^\s<>"'`]+}i
  MAX_PREVIEWS = 3
  FINAL_PUNCTUATION = /[.,;:!?)\]}»”’]+\z/

  # Les liens vers Terranova lui-même ne s'aperçoivent pas : on y est déjà.
  def self.internal_hosts
    @internal_hosts ||= [
      Rails.application.config.action_mailer.default_url_options&.dig(:host),
      ENV["APP_HOST"], *Address.hosts, "terranova.semisto.org", "localhost", "127.0.0.1"
    ].compact_blank.map(&:downcase).uniq.freeze
  end

  included do
    belongs_to :link_preview, optional: true
    # Le lien a changé (ou disparu) à la modification : l'ancienne carte part
    # avec la diffusion de l'édition, la nouvelle arrive par le job.
    before_save :forget_stale_preview, if: -> { persisted? && will_save_change_to_body? }
    # UN seul `after_commit` : déclarer la même méthode en `after_create_commit`
    # puis `after_update_commit`, Rails ne garde que le second.
    after_commit :schedule_preview, on: %i[create update], if: -> { previously_new_record? || saved_change_to_body? }
  end

  # Les liens http(s) du message qui ne mènent pas à Terranova, dans l'ordre,
  # sans doublon, trois au plus. Le corps riche est lu par ses `href` : le
  # miroir texte d'un lien riche n'en garde que le libellé.
  def external_links
    candidates = []
    candidates.concat(Array(rich_body.body.links)) if respond_to?(:rich_body?) && rich_body? && rich_body.body.present?
    candidates.concat(body.to_s.scan(LINK))
    candidates.map { |link| link.to_s.sub(FINAL_PUNCTUATION, "") }.select { |link| LinkPreviewing.external?(link) }
              .uniq.first(MAX_PREVIEWS)
  end

  def first_external_link = external_links.first

  def self.external?(link)
    uri = URI.parse(link)
    uri.is_a?(URI::HTTP) && uri.host.present? && !internal_hosts.include?(uri.host.downcase)
  rescue URI::Error
    false
  end

  # Les cartes prêtes, dans l'ordre des liens. Un seul lien (le cas courant) ne
  # coûte aucune requête de plus : sa carte est l'association préchargée.
  def visible_previews
    return [] if link_preview_masque?

    first = link_preview if link_preview&.ready?
    other = (@preloaded_links || external_links).drop(1)
    return [ first ].compact if other.empty?

    ready = @preloaded_previews || LinkPreview.where(url_digest: other.map { |url| LinkPreview.digest(url) }, status: "ready")
                                               .with_attached_image.index_by(&:url)
    [ first, *other.map { |url| ready[url] } ].compact
  end

  # Les cartes des liens SUIVANTS de tout un fil, en une requête (2026-10-28) :
  # sans ça, chaque message à plusieurs liens en payait une au rendu.
  # Les liens lus ici servent aussi au rendu : lire un corps riche, c'est le
  # reparser.
  def self.preload!(messages)
    other = messages.reject(&:link_preview_masque?).to_h do |m|
      m.preloaded_links = m.external_links
      [ m, m.preloaded_links.drop(1) ]
    end.reject { |_, links| links.empty? }
    return if other.empty?

    digests = other.values.flatten.uniq.map { |url| LinkPreview.digest(url) }
    ready = LinkPreview.where(url_digest: digests, status: "ready").with_attached_image.index_by(&:url)
    other.each_key { |m| m.preloaded_previews = ready }
  end

  attr_accessor :preloaded_links
  attr_writer :preloaded_previews

  def hide_preview!
    update!(link_preview_masque: true, link_preview: nil)
  end

  private

  def forget_stale_preview
    self.link_preview = nil if link_preview && link_preview.url != first_external_link
  end

  # Un message à plusieurs liens repasse par le job même quand le premier a déjà
  # sa carte : un lien ajouté en modifiant le message doit avoir la sienne. Le
  # job ne refait rien de ce qui est en cache.
  def schedule_preview
    return if link_preview_masque?

    links = external_links
    return if links.empty? || (link_preview_id.present? && links.size == 1)

    LinkPreviewJob.perform_later(self, links.first)
  end
end
