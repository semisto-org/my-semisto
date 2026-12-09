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
end
