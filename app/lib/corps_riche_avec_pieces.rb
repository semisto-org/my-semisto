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

  # Les sgid des pièces que ce rich text porte déjà.
  def self.sgids_de(rich_text)
    Array(rich_text&.body&.attachments).filter_map { _1.node["sgid"].presence }
  end

  # Lève `ApiDirectUpload::Refused` (invalid_signed_id, upload_incomplete) si un
  # fichier neuf n'est pas celui de cette personne dans ce hub.
  def self.resoudre(html, user:, hub:, existants: [])
    html = html.to_s
    return html unless html.include?(TAG)

    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css(TAG).each do |noeud|
      if noeud["signed-id"].present?
        blob = ApiDirectUpload.blob_for!(noeud["signed-id"], user: user, hub: hub)
        piece = ActionText::Attachment.from_attachable(blob, caption: noeud["caption"].presence)
        noeud.replace(Nokogiri::HTML5.fragment(piece.to_html))
      elsif noeud["sgid"].present? && existants.include?(noeud["sgid"])
        # Gardée telle que le stockage l'a écrite.
        next
      else
        noeud.remove
      end
    end
    fragment.to_html
  end
end
