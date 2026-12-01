# Les aperçus riches des liens externes d'un message (#1445) — lignes de salon
# et messages directs. Comme Slack : une carte par lien, trois au plus,
# récupérées en job après l'envoi, et l'auteur peut les masquer
# (`link_preview_masque`, qui tient aussi à travers une modification du
# message). Le PREMIER lien a sa colonne (`link_preview_id`) ; les suivants
# retrouvent leur carte par l'URL, dans le cache partagé (`LinkPreview`).
#
# Le modèle qui inclut ce module définit `diffuser_apercu` : la rediffusion de
# SA ligne, qui fait arriver la carte en direct dans le fil.
module ApercuDeLien
  extend ActiveSupport::Concern

  LIEN = %r{https?://[^\s<>"'`]+}i
  APERCUS_MAX = 3
  PONCTUATION_FINALE = /[.,;:!?)\]}»”’]+\z/

  # Les liens vers Terranova lui-même ne s'aperçoivent pas : on y est déjà.
  def self.hotes_internes
    @hotes_internes ||= [
      Rails.application.config.action_mailer.default_url_options&.dig(:host),
      ENV["APP_HOST"], *Adresse.hotes, "terranova.semisto.org", "localhost", "127.0.0.1"
    ].compact_blank.map(&:downcase).uniq.freeze
  end

  included do
    belongs_to :link_preview, optional: true
    # Le lien a changé (ou disparu) à la modification : l'ancienne carte part
    # avec la diffusion de l'édition, la nouvelle arrive par le job.
    before_save :oublier_apercu_perime, if: -> { persisted? && will_save_change_to_body? }
    # UN seul `after_commit` : déclarer la même méthode en `after_create_commit`
    # puis `after_update_commit`, Rails ne garde que le second.
    after_commit :programmer_apercu, on: %i[create update], if: -> { previously_new_record? || saved_change_to_body? }
  end

  # Les liens http(s) du message qui ne mènent pas à Terranova, dans l'ordre,
  # sans doublon, trois au plus. Le corps riche est lu par ses `href` : le
  # miroir texte d'un lien riche n'en garde que le libellé.
  def liens_externes
    candidats = []
    candidats.concat(Array(rich_body.body.links)) if respond_to?(:rich_body?) && rich_body? && rich_body.body.present?
    candidats.concat(body.to_s.scan(LIEN))
    candidats.map { |lien| lien.to_s.sub(PONCTUATION_FINALE, "") }.select { |lien| ApercuDeLien.externe?(lien) }
              .uniq.first(APERCUS_MAX)
  end

  def premier_lien_externe = liens_externes.first

  def self.externe?(lien)
    uri = URI.parse(lien)
    uri.is_a?(URI::HTTP) && uri.host.present? && !hotes_internes.include?(uri.host.downcase)
  rescue URI::Error
    false
  end

  # Les cartes prêtes, dans l'ordre des liens. Un seul lien (le cas courant) ne
  # coûte aucune requête de plus : sa carte est l'association préchargée.
  def apercus_visibles
    return [] if link_preview_masque?

    premiere = link_preview if link_preview&.ready?
    autres = (@liens_precharges || liens_externes).drop(1)
    return [ premiere ].compact if autres.empty?

    pretes = @apercus_precharges || LinkPreview.where(url_digest: autres.map { |url| LinkPreview.digest(url) }, status: "ready")
                                               .with_attached_image.index_by(&:url)
    [ premiere, *autres.map { |url| pretes[url] } ].compact
  end

  # Les cartes des liens SUIVANTS de tout un fil, en une requête (2026-10-28) :
  # sans ça, chaque message à plusieurs liens en payait une au rendu.
  # Les liens lus ici servent aussi au rendu : lire un corps riche, c'est le
  # reparser.
  def self.precharger!(messages)
    autres = messages.reject(&:link_preview_masque?).to_h do |m|
      m.liens_precharges = m.liens_externes
      [ m, m.liens_precharges.drop(1) ]
    end.reject { |_, liens| liens.empty? }
    return if autres.empty?

    digests = autres.values.flatten.uniq.map { |url| LinkPreview.digest(url) }
    pretes = LinkPreview.where(url_digest: digests, status: "ready").with_attached_image.index_by(&:url)
    autres.each_key { |m| m.apercus_precharges = pretes }
  end

  attr_accessor :liens_precharges
  attr_writer :apercus_precharges

  def masquer_apercu!
    update!(link_preview_masque: true, link_preview: nil)
  end

  private

  def oublier_apercu_perime
    self.link_preview = nil if link_preview && link_preview.url != premier_lien_externe
  end

  # Un message à plusieurs liens repasse par le job même quand le premier a déjà
  # sa carte : un lien ajouté en modifiant le message doit avoir la sienne. Le
  # job ne refait rien de ce qui est en cache.
  def programmer_apercu
    return if link_preview_masque?

    liens = liens_externes
    return if liens.empty? || (link_preview_id.present? && liens.size == 1)

    LinkPreviewJob.perform_later(self, liens.first)
  end
end
