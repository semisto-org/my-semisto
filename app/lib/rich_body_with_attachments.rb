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
#   · un contenu de l'éditeur v1 sans sgid (`content-type` en `application/vnd.actiontext.…`
#     et son `content` : un filet horizontal) ou une image distante (`url`) : gardé
#     s'il est EXACTEMENT celui qu'un corps portait déjà (clé `content:…` de
#     `sgids_of`), jamais quand il est inventé ;
#   · toute autre : retirée sans bruit, elle n'a jamais pu s'afficher.
#
#   · un jeton `<bloc-garde>` : une vidéo, un cadre intégré, un bloc dépliable… que
#     l'éditeur ne sait pas éditer (voir `PreservedBlocks`). Il reprend le nœud d'origine
#     du corps stocké s'il y est encore ; un jeton inconnu et tout bloc de ce genre
#     envoyé brut sont retirés. Le serveur n'accepte jamais une telle balise du client.
#
# Une pièce absente du HTML renvoyé est une pièce retirée : ActionText la détache.
module RichBodyWithAttachments
  TAG = ActionText::Attachment.tag_name
  GUARDS = %w[sgid caption presentation].freeze
  # Ce qu'un contenu sans sgid garde de ses attributs (le reste n'a pas de sens).
  RECORD_NOT_FOUND = "Pièce jointe introuvable".freeze
  CONTENT_GUARDS = %w[content-type content url width height filename filesize caption presentation].freeze
  CONTENT_TYPE = %r{\Aapplication/vnd\.actiontext\.}i
  # Le style d'un surlignage : couleur du texte et du fond, valeurs sans piège
  # (`var(--…)` du thème de l'éditeur v1 compris, que l'assainisseur effacerait).
  SAFE_STYLE = /\A\s*(?:(?:background-color|color)\s*:\s*[#\w\s(),.%-]{1,60}\s*;?\s*)+\z/i

  # La clé d'une pièce SANS sgid (contenu de l'éditeur v1, image distante) : son
  # type, son contenu et son adresse. Une pièce du même corps s'y reconnaît, une
  # pièce inventée non.
  def self.key_of(node)
    "contenu:" + Digest::SHA256.hexdigest([ node["content-type"], node["content"], node["url"] ].join("\0"))
  end

  # La liste de ce qu'un corps porte déjà (`sgids_of`) : les sgid et clés de ses pièces,
  # et dans `blocks` les blocs gardés intacts (`PreservedBlocks.inventaire`).
  class Existing < Array
    attr_accessor :blocks
  end

  # Ce que ces rich texts portent déjà : les sgid de leurs pièces, la clé de chacune de
  # celles qui n'en ont pas, et leurs blocs gardés. C'est la seule liste de ce qui peut se
  # garder. Plusieurs corps seulement pour une série et son occurrence (même famille).
  def self.sgids_of(*rich_texts)
    keys = rich_texts.flat_map do |rich_text|
      Array(rich_text&.body&.attachments).map(&:node).filter_map do |node|
        node["sgid"].presence || (key_of(node) if node["signed-id"].blank?)
      end
    end
    Existing.new(keys.uniq).tap { |list| list.blocks = PreservedBlocks.gather(*rich_texts.map { PreservedBlocks.inventory(_1) }) }
  end

  # Lève `ApiDirectUpload::Refused` (invalid_signed_id, upload_incomplete) si un
  # fichier neuf n'est pas celui de cette personne dans ce hub.
  def self.resolve(html, user:, hub:, existing: [])
    # Normaliser comme ActionText AVANT de trier : une figure `data-trix-attachment`
    # devient une balise `action-text-attachment`, la casse et les formes
    # alternatives disparaissent. Sans cela, ce que le tri ne voit pas est tout de
    # même lu comme une pièce à l'enregistrement.
    html = ActionText::Content.new(html.to_s).to_html
    return html unless html.include?(TAG) || html.match?(PreservedBlocks.block_pattern)

    fragment = Nokogiri::HTML5.fragment(html)
    # Un bloc refusé brut n'est gardé que s'il est un exemplaire du corps stocké ; les
    # jetons reprennent leur nœud d'origine après le tri des pièces (le nœud a déjà été
    # jugé quand le corps a été stocké). Une seule réserve pour les deux : pas de duplication.
    reserve = PreservedBlocks.reserve(existing.respond_to?(:blocks) ? existing.blocks : nil)
    PreservedBlocks.remove_raw(fragment, reserve)
    fragment.css(TAG).each do |node|
      if node["signed-id"].present?
        blob = ApiDirectUpload.blob_for!(node["signed-id"], user: user, hub: hub)
        record = ActionText::Attachment.from_attachable(blob, caption: node["caption"].presence)
        node.replace(Nokogiri::HTML5.fragment(record.to_html))
      elsif node["sgid"].present? && existing.include?(node["sgid"])
        # Gardée : seuls le sgid, la légende et la présentation survivent, le
        # reste (url, content, filename…) se relit du fichier à l'enregistrement.
        node.attribute_nodes.each { node.remove_attribute(_1.name) unless GUARDS.include?(_1.name) }
      elsif node["sgid"].blank? && node["signed-id"].blank? && existing.include?(key_of(node))
        node.attribute_nodes.each { node.remove_attribute(_1.name) unless CONTENT_GUARDS.include?(_1.name) }
      else
        node.remove
      end
    end
    PreservedBlocks.give_back(fragment, reserve)
    fragment.to_html
  end

  # Le HTML source assaini, pièces jointes comprises (`<action-text-attachment>`),
  # chacune décrite pour l'éditeur (nom, taille, type, et l'adresse d'une image) :
  # ActionText ne stocke que le sgid, le reste vient du fichier. `advance` : le
  # texte d'une note garde aussi ses tableaux, son surlignage et ses cases à cocher.
  def self.source_html(rich_text, advance: true)
    sanitizer = Rails::HTML5::SafeListSanitizer
    tags = sanitizer.allowed_tags.to_a + [ TAG, PreservedBlocks::TAG ]
    attributes = sanitizer.allowed_attributes.to_a + %w[sgid caption presentation content-type content url cle genre]
    source = rich_text&.body&.to_html.to_s
    # Vidéo, cadre intégré, bloc dépliable… : remplacés par un jeton AVANT tout, l'éditeur
    # ne reçoit jamais ces balises (voir `PreservedBlocks`).
    source = PreservedBlocks.tokenize_blocks(Nokogiri::HTML5.fragment(source)).to_html if source.match?(PreservedBlocks.block_pattern)
    styles = []
    if advance
      tags += %w[table thead tbody tfoot tr th td mark]
      attributes += %w[role aria-checked tabindex __lexicallisttype colspan rowspan]
      # Le style d'un surlignage passe hors de l'assainisseur (il effacerait
      # `var(--…)`) : relevé ici, remis sur chaque `mark` après, s'il est sûr.
      styles = Nokogiri::HTML5.fragment(source).css("mark").map { |m| m["style"].to_s.strip.presence }
    end
    html = ActionController::Base.helpers.sanitize(source, tags: tags, attributes: attributes)
    html = restore_styles(html, styles) if advance && styles.any?
    return html unless html.include?(TAG)

    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css(TAG).each do |node|
      next describe_attachment_without_sgid(node) if node["sgid"].blank?

      attachable = localize_links(node["sgid"])
      node.attribute_nodes.each { node.remove_attribute(_1.name) unless GUARDS.include?(_1.name) }
      next node["filename"] = RECORD_NOT_FOUND unless attachable.is_a?(ActiveStorage::Blob)

      node["filename"] = attachable.filename.to_s
      node["filesize"] = attachable.byte_size.to_s
      node["content-type"] = attachable.content_type.to_s
      # L'adresse d'une image ou d'une note vocale : l'éditeur la montre ou la joue.
      node["url"] = Rails.application.routes.url_helpers.rails_blob_path(attachable, only_path: true) if attachable.image? || attachable.audio?
    end
    fragment.to_html
  end

  # La pièce d'un sgid, ou nil : un fichier purgé ou un sgid qui ne se lit plus reste
  # un bloc de l'éditeur (nom `RECORD_NOT_FOUND`), que son sgid garde.
  def self.localize_links(sgid)
    GlobalID::Locator.locate_signed(sgid.to_s, for: ActionText::Attachable::LOCATOR_NAME)
  rescue ActiveRecord::RecordNotFound
    nil
  end
  private_class_method :localize_links

  # Le prédicat COMMUN d'une pièce sans sgid (ni signed-id) : gardable si c'est un
  # contenu de l'éditeur v1 (`CONTENT_TYPE`, son `content` présent et sans pièce
  # imbriquée) ou une image `image/…` d'adresse sûre. Tout le reste (un filet
  # `text/html`, une image distante sans type d'image) est supprimé à l'enregistrement
  # (`describe_attachment_without_sgid`) : `RichEditor.readable_back_with_attachments?` et
  # `Note#editable_in_app?` refusent donc le corps qui en porte, plutôt que de le perdre.
  def self.keepable_attachment_without_sgid?(node)
    type = node["content-type"].to_s
    content = node["content"].to_s
    if type.match?(CONTENT_TYPE)
      content.present? && !content.match?(/action-text-attachment/i)
    else
      type.start_with?("image/") && node["url"].to_s.strip.match?(SafeRichAttachments::SAFE_ADDRESS)
    end
  end

  # Un `<img>` brut (vieux corps ActionText) que l'éditeur garde : adresse sûre.
  def self.raw_image_keepable?(node) = node["src"].to_s.strip.match?(SafeRichAttachments::SAFE_ADDRESS)

  # Ce corps (HTML) porte-t-il une pièce ou une image que l'éditeur perdrait ?
  def self.lost_attachment?(fragment)
    # Ce qui est dans un bloc gardé (`PreservedBlocks`) revient tel que stocké : pas jugé ici.
    outside_blocks = ->(n) { !PreservedBlocks.in_block?(n) }
    fragment.css(TAG).select(&outside_blocks).any? { |n| n["sgid"].blank? && n["signed-id"].blank? && !keepable_attachment_without_sgid?(n) } ||
      fragment.css("img").select(&outside_blocks).any? { |n| !raw_image_keepable?(n) }
  end

  # Une pièce sans sgid : voir `keepable_attachment_without_sgid?` ; le reste part.
  def self.describe_attachment_without_sgid(node)
    return node.remove unless keepable_attachment_without_sgid?(node)

    node.attribute_nodes.each { node.remove_attribute(_1.name) unless CONTENT_GUARDS.include?(_1.name) }
  end
  private_class_method :describe_attachment_without_sgid

  def self.restore_styles(html, styles)
    fragment = Nokogiri::HTML5.fragment(html)
    marks = fragment.css("mark")
    return html unless marks.size == styles.size

    marks.zip(styles).each do |mark, style|
      style&.match?(SAFE_STYLE) ? mark["style"] = style : mark.remove_attribute("style")
    end
    fragment.to_html
  end
  private_class_method :restore_styles
end
