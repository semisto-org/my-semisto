# Le corps riche que l'éditeur React envoie avec ses pièces jointes (messages et
# documents de projet à la correction). Le HTML porte trois sortes de balises
# `<action-text-attachment>` :
#
#   · `sgid` : une pièce DÉJÀ jointe à ce corps, que l'éditeur a gardée. Elle ne
#     passe que si elle y est encore : un sgid vu ailleurs (un autre hub) ne
#     s'attache jamais par ce chemin ;
#   · `signed-id` : un fichier neuf, envoyé par `POST /api/v1/direct_uploads`. Le
#     blob doit avoir été réservé par CETTE personne pour CE hub
#     (`ApiDirectUpload.blob_for!`) ; il devient une vraie pièce ActionText ;
#   · toute autre : retirée sans bruit, elle n'a jamais pu s'afficher.
#
# Une pièce absente du HTML renvoyé est une pièce retirée : ActionText la détache.
module CorpsRicheAvecPieces
  TAG = ActionText::Attachment.tag_name
  GARDES = %w[sgid caption presentation].freeze
  # Le style d'un surlignage : couleur du texte et du fond, valeurs sans piège
  # (`var(--…)` du thème de l'éditeur v1 compris, que l'assainisseur effacerait).
  STYLE_SUR = /\A\s*(?:(?:background-color|color)\s*:\s*[#\w\s(),.%-]{1,60}\s*;?\s*)+\z/i

  # Les sgid des pièces que ce rich text porte déjà.
  def self.sgids_de(rich_text)
    Array(rich_text&.body&.attachments).filter_map { _1.node["sgid"].presence }
  end

  # Lève `ApiDirectUpload::Refused` (invalid_signed_id, upload_incomplete) si un
  # fichier neuf n'est pas celui de cette personne dans ce hub.
  def self.resoudre(html, user:, hub:, existants: [])
    # Normaliser comme ActionText AVANT de trier : une figure `data-trix-attachment`
    # devient une balise `action-text-attachment`, la casse et les formes
    # alternatives disparaissent. Sans cela, ce que le tri ne voit pas est tout de
    # même lu comme une pièce à l'enregistrement.
    html = ActionText::Content.new(html.to_s).to_html
    return html unless html.include?(TAG)

    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css(TAG).each do |noeud|
      if noeud["signed-id"].present?
        blob = ApiDirectUpload.blob_for!(noeud["signed-id"], user: user, hub: hub)
        piece = ActionText::Attachment.from_attachable(blob, caption: noeud["caption"].presence)
        noeud.replace(Nokogiri::HTML5.fragment(piece.to_html))
      elsif noeud["sgid"].present? && existants.include?(noeud["sgid"])
        # Gardée : seuls le sgid, la légende et la présentation survivent, le
        # reste (url, content, filename…) se relit du fichier à l'enregistrement.
        noeud.attribute_nodes.each { noeud.remove_attribute(_1.name) unless GARDES.include?(_1.name) }
      else
        noeud.remove
      end
    end
    fragment.to_html
  end

  # Le HTML source assaini, pièces jointes comprises (`<action-text-attachment>`),
  # chacune décrite pour l'éditeur (nom, taille, type, et l'adresse d'une image) :
  # ActionText ne stocke que le sgid, le reste vient du fichier. `avance` : le
  # texte d'une note garde aussi ses tableaux, son surlignage et ses cases à cocher.
  def self.source_html(rich_text, avance: false)
    sanitizer = Rails::HTML5::SafeListSanitizer
    tags = sanitizer.allowed_tags.to_a + [ TAG ]
    attributs = sanitizer.allowed_attributes.to_a + %w[sgid caption presentation]
    source = rich_text&.body&.to_html.to_s
    styles = []
    if avance
      tags += %w[table thead tbody tfoot tr th td mark]
      attributs += %w[role aria-checked tabindex __lexicallisttype colspan rowspan]
      # Le style d'un surlignage passe hors de l'assainisseur (il effacerait
      # `var(--…)`) : relevé ici, remis sur chaque `mark` après, s'il est sûr.
      styles = Nokogiri::HTML5.fragment(source).css("mark").map { |m| m["style"].to_s.strip.presence }
    end
    html = ActionController::Base.helpers.sanitize(source, tags: tags, attributes: attributs)
    html = remettre_les_styles(html, styles) if avance && styles.any?
    return html unless html.include?(TAG)

    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css(TAG).each do |noeud|
      blob = GlobalID::Locator.locate_signed(noeud["sgid"].to_s, for: ActionText::Attachable::LOCATOR_NAME)
      next noeud.remove unless blob.is_a?(ActiveStorage::Blob)

      noeud.attribute_nodes.each { noeud.remove_attribute(_1.name) unless GARDES.include?(_1.name) }
      noeud["filename"] = blob.filename.to_s
      noeud["filesize"] = blob.byte_size.to_s
      noeud["content-type"] = blob.content_type.to_s
      noeud["url"] = Rails.application.routes.url_helpers.rails_blob_path(blob, only_path: true) if blob.image?
    end
    fragment.to_html
  end

  def self.remettre_les_styles(html, styles)
    fragment = Nokogiri::HTML5.fragment(html)
    marques = fragment.css("mark")
    return html unless marques.size == styles.size

    marques.zip(styles).each do |marque, style|
      style&.match?(STYLE_SUR) ? marque["style"] = style : marque.remove_attribute("style")
    end
    fragment.to_html
  end
  private_class_method :remettre_les_styles
end
