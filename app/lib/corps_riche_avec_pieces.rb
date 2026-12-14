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
#     s'il est EXACTEMENT celui qu'un corps portait déjà (clé `contenu:…` de
#     `sgids_de`), jamais quand il est inventé ;
#   · toute autre : retirée sans bruit, elle n'a jamais pu s'afficher.
#
#   · un jeton `<bloc-garde>` : une vidéo, un cadre intégré, un bloc dépliable… que
#     l'éditeur ne sait pas éditer (voir `BlocsGardes`). Il reprend le nœud d'origine
#     du corps stocké s'il y est encore ; un jeton inconnu et tout bloc de ce genre
#     envoyé brut sont retirés. Le serveur n'accepte jamais une telle balise du client.
#
# Une pièce absente du HTML renvoyé est une pièce retirée : ActionText la détache.
module CorpsRicheAvecPieces
  TAG = ActionText::Attachment.tag_name
  GARDES = %w[sgid caption presentation].freeze
  # Ce qu'un contenu sans sgid garde de ses attributs (le reste n'a pas de sens).
  PIECE_INTROUVABLE = "Pièce jointe introuvable".freeze
  GARDES_CONTENU = %w[content-type content url width height filename filesize caption presentation].freeze
  TYPE_CONTENU = %r{\Aapplication/vnd\.actiontext\.}i
  # Le style d'un surlignage : couleur du texte et du fond, valeurs sans piège
  # (`var(--…)` du thème de l'éditeur v1 compris, que l'assainisseur effacerait).
  STYLE_SUR = /\A\s*(?:(?:background-color|color)\s*:\s*[#\w\s(),.%-]{1,60}\s*;?\s*)+\z/i

  # La clé d'une pièce SANS sgid (contenu de l'éditeur v1, image distante) : son
  # type, son contenu et son adresse. Une pièce du même corps s'y reconnaît, une
  # pièce inventée non.
  def self.cle_de(noeud)
    "contenu:" + Digest::SHA256.hexdigest([ noeud["content-type"], noeud["content"], noeud["url"] ].join("\0"))
  end

  # La liste de ce qu'un corps porte déjà (`sgids_de`) : les sgid et clés de ses pièces,
  # et dans `blocs` les blocs gardés intacts (`BlocsGardes.inventaire`).
  class Existants < Array
    attr_accessor :blocs
  end

  # Ce que ces rich texts portent déjà : les sgid de leurs pièces, la clé de chacune de
  # celles qui n'en ont pas, et leurs blocs gardés. C'est la seule liste de ce qui peut se
  # garder. Plusieurs corps seulement pour une série et son occurrence (même famille).
  def self.sgids_de(*rich_texts)
    cles = rich_texts.flat_map do |rich_text|
      Array(rich_text&.body&.attachments).map(&:node).filter_map do |noeud|
        noeud["sgid"].presence || (cle_de(noeud) if noeud["signed-id"].blank?)
      end
    end
    Existants.new(cles.uniq).tap { |liste| liste.blocs = BlocsGardes.reunir(*rich_texts.map { BlocsGardes.inventaire(_1) }) }
  end

  # Lève `ApiDirectUpload::Refused` (invalid_signed_id, upload_incomplete) si un
  # fichier neuf n'est pas celui de cette personne dans ce hub.
  def self.resoudre(html, user:, hub:, existants: [])
    # Normaliser comme ActionText AVANT de trier : une figure `data-trix-attachment`
    # devient une balise `action-text-attachment`, la casse et les formes
    # alternatives disparaissent. Sans cela, ce que le tri ne voit pas est tout de
    # même lu comme une pièce à l'enregistrement.
    html = ActionText::Content.new(html.to_s).to_html
    return html unless html.include?(TAG) || html.match?(BlocsGardes.motif)

    fragment = Nokogiri::HTML5.fragment(html)
    # Un bloc refusé brut n'est gardé que s'il est un exemplaire du corps stocké ; les
    # jetons reprennent leur nœud d'origine après le tri des pièces (le nœud a déjà été
    # jugé quand le corps a été stocké). Une seule réserve pour les deux : pas de duplication.
    reserve = BlocsGardes.reserve(existants.respond_to?(:blocs) ? existants.blocs : nil)
    BlocsGardes.retirer_bruts(fragment, reserve)
    fragment.css(TAG).each do |noeud|
      if noeud["signed-id"].present?
        blob = ApiDirectUpload.blob_for!(noeud["signed-id"], user: user, hub: hub)
        piece = ActionText::Attachment.from_attachable(blob, caption: noeud["caption"].presence)
        noeud.replace(Nokogiri::HTML5.fragment(piece.to_html))
      elsif noeud["sgid"].present? && existants.include?(noeud["sgid"])
        # Gardée : seuls le sgid, la légende et la présentation survivent, le
        # reste (url, content, filename…) se relit du fichier à l'enregistrement.
        noeud.attribute_nodes.each { noeud.remove_attribute(_1.name) unless GARDES.include?(_1.name) }
      elsif noeud["sgid"].blank? && noeud["signed-id"].blank? && existants.include?(cle_de(noeud))
        noeud.attribute_nodes.each { noeud.remove_attribute(_1.name) unless GARDES_CONTENU.include?(_1.name) }
      else
        noeud.remove
      end
    end
    BlocsGardes.restituer(fragment, reserve)
    fragment.to_html
  end

  # Le HTML source assaini, pièces jointes comprises (`<action-text-attachment>`),
  # chacune décrite pour l'éditeur (nom, taille, type, et l'adresse d'une image) :
  # ActionText ne stocke que le sgid, le reste vient du fichier. `avance` : le
  # texte d'une note garde aussi ses tableaux, son surlignage et ses cases à cocher.
  def self.source_html(rich_text, avance: true)
    sanitizer = Rails::HTML5::SafeListSanitizer
    tags = sanitizer.allowed_tags.to_a + [ TAG, BlocsGardes::TAG ]
    attributs = sanitizer.allowed_attributes.to_a + %w[sgid caption presentation content-type content url cle genre]
    source = rich_text&.body&.to_html.to_s
    # Vidéo, cadre intégré, bloc dépliable… : remplacés par un jeton AVANT tout, l'éditeur
    # ne reçoit jamais ces balises (voir `BlocsGardes`).
    source = BlocsGardes.jetonner(Nokogiri::HTML5.fragment(source)).to_html if source.match?(BlocsGardes.motif)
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
      next decrire_une_piece_sans_sgid(noeud) if noeud["sgid"].blank?

      attachable = localiser(noeud["sgid"])
      noeud.attribute_nodes.each { noeud.remove_attribute(_1.name) unless GARDES.include?(_1.name) }
      next noeud["filename"] = PIECE_INTROUVABLE unless attachable.is_a?(ActiveStorage::Blob)

      noeud["filename"] = attachable.filename.to_s
      noeud["filesize"] = attachable.byte_size.to_s
      noeud["content-type"] = attachable.content_type.to_s
      # L'adresse d'une image ou d'une note vocale : l'éditeur la montre ou la joue.
      noeud["url"] = Rails.application.routes.url_helpers.rails_blob_path(attachable, only_path: true) if attachable.image? || attachable.audio?
    end
    fragment.to_html
  end

  # La pièce d'un sgid, ou nil : un fichier purgé ou un sgid qui ne se lit plus reste
  # un bloc de l'éditeur (nom `PIECE_INTROUVABLE`), que son sgid garde.
  def self.localiser(sgid)
    GlobalID::Locator.locate_signed(sgid.to_s, for: ActionText::Attachable::LOCATOR_NAME)
  rescue ActiveRecord::RecordNotFound
    nil
  end
  private_class_method :localiser

  # Le prédicat COMMUN d'une pièce sans sgid (ni signed-id) : gardable si c'est un
  # contenu de l'éditeur v1 (`TYPE_CONTENU`, son `content` présent et sans pièce
  # imbriquée) ou une image `image/…` d'adresse sûre. Tout le reste (un filet
  # `text/html`, une image distante sans type d'image) est supprimé à l'enregistrement
  # (`decrire_une_piece_sans_sgid`) : `EditeurRiche.relisible_avec_pieces?` et
  # `Note#editable_in_app?` refusent donc le corps qui en porte, plutôt que de le perdre.
  def self.piece_sans_sgid_gardable?(noeud)
    type = noeud["content-type"].to_s
    contenu = noeud["content"].to_s
    if type.match?(TYPE_CONTENU)
      contenu.present? && !contenu.match?(/action-text-attachment/i)
    else
      type.start_with?("image/") && noeud["url"].to_s.strip.match?(PiecesRichesSures::ADRESSE_SURE)
    end
  end

  # Un `<img>` brut (vieux corps ActionText) que l'éditeur garde : adresse sûre.
  def self.image_brute_gardable?(noeud) = noeud["src"].to_s.strip.match?(PiecesRichesSures::ADRESSE_SURE)

  # Ce corps (HTML) porte-t-il une pièce ou une image que l'éditeur perdrait ?
  def self.piece_perdue?(fragment)
    # Ce qui est dans un bloc gardé (`BlocsGardes`) revient tel que stocké : pas jugé ici.
    hors_blocs = ->(n) { !BlocsGardes.dans_un_bloc?(n) }
    fragment.css(TAG).select(&hors_blocs).any? { |n| n["sgid"].blank? && n["signed-id"].blank? && !piece_sans_sgid_gardable?(n) } ||
      fragment.css("img").select(&hors_blocs).any? { |n| !image_brute_gardable?(n) }
  end

  # Une pièce sans sgid : voir `piece_sans_sgid_gardable?` ; le reste part.
  def self.decrire_une_piece_sans_sgid(noeud)
    return noeud.remove unless piece_sans_sgid_gardable?(noeud)

    noeud.attribute_nodes.each { noeud.remove_attribute(_1.name) unless GARDES_CONTENU.include?(_1.name) }
  end
  private_class_method :decrire_une_piece_sans_sgid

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
