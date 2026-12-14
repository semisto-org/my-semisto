# Les blocs que l'éditeur riche ne sait pas éditer (`EditeurRiche::REFUSEES` : vidéo,
# son, cadre intégré, objet, bloc dépliable, liste de définitions) mais qu'un corps
# ActionText venu de la v1 peut porter. Ils traversent l'éditeur comme des blocs
# ATOMIQUES gardés intacts, sur le modèle des pièces jointes (`CorpsRicheAvecPieces`) :
#
#   · à l'aller (`jetonner`), chaque bloc refusé de premier niveau, avec son contenu,
#     est remplacé par un jeton opaque `<bloc-garde cle="bloc:…" genre="video">`.
#     L'éditeur ne reçoit donc JAMAIS un `<iframe>` ou un `<video>` : seulement de
#     quoi afficher une étiquette ;
#   · au retour (`restituer`), le jeton est remplacé par le nœud d'origine, relu dans
#     le corps DÉJÀ stocké. La clé est l'empreinte du bloc stocké : un jeton inconnu,
#     falsifié ou venu d'un autre enregistrement ne retrouve rien et disparaît. Un
#     bloc refusé brut, envoyé par le client, est retiré. Chaque exemplaire stocké ne
#     revient qu'autant de fois qu'il y est (un jeton collé deux fois ne le duplique pas).
#
# La personne peut donc retirer ou déplacer un bloc gardé, jamais le modifier ni en
# créer : le serveur n'accepte jamais de balise refusée venue du client.
module BlocsGardes
  TAG = "bloc-garde".freeze
  GENRES = {
    "video" => "video", "audio" => "audio", "source" => "media", "iframe" => "cadre",
    "object" => "objet", "embed" => "objet", "details" => "depliable", "summary" => "depliable",
    "dl" => "definitions", "dt" => "definitions", "dd" => "definitions"
  }.freeze

  # Le bloc est-il dans un bloc refusé (donc gardé tel quel avec lui) ?
  def self.dans_un_bloc?(noeud) = noeud.ancestors.any? { |a| a.element? && EditeurRiche::REFUSEES.include?(a.name) }

  # Les blocs refusés de premier niveau d'un fragment (sans ceux qu'ils contiennent).
  def self.exterieurs(fragment)
    fragment.css(EditeurRiche::REFUSEES.join(",")).reject { |n| dans_un_bloc?(n) }
  end

  def self.cle_de(html) = "bloc:" + Digest::SHA256.hexdigest(html.to_s)

  # Ce que ce rich text porte déjà : `{ cle => [html, ...] }`, un html par exemplaire.
  # C'est la seule liste de ce qui peut revenir.
  def self.inventaire(rich_text)
    source = rich_text&.body&.to_html.to_s
    return {} unless source.match?(motif)

    exterieurs(Nokogiri::HTML5.fragment(source)).each_with_object(Hash.new { |h, k| h[k] = [] }) do |noeud, blocs|
      html = noeud.to_html
      blocs[cle_de(html)] << html
    end.to_h
  end

  # Remplace chaque bloc refusé de premier niveau par son jeton (le fragment est modifié).
  def self.jetonner(fragment)
    exterieurs(fragment).each do |noeud|
      jeton = fragment.document.create_element(TAG, "cle" => cle_de(noeud.to_html), "genre" => GENRES.fetch(noeud.name))
      noeud.replace(jeton)
    end
    fragment
  end

  # Le retour du client, en deux temps. D'abord `retirer_bruts` : tout bloc refusé
  # encore là vient du client, jamais du corps stocké (le nœud d'origine ne revient que
  # par un jeton).
  def self.retirer_bruts(fragment)
    exterieurs(fragment).each(&:remove)
    fragment
  end

  # Puis `restituer`, une fois les pièces jointes triées : les jetons reconnus reprennent
  # leur nœud d'origine, les autres (inconnu, falsifié, d'un autre enregistrement) sont
  # retirés. `blocs` : `inventaire` du corps stocké.
  def self.restituer(fragment, blocs)
    reste = (blocs || {}).transform_values(&:dup)
    fragment.css(TAG).each do |jeton|
      html = reste[jeton["cle"].to_s]&.shift
      html ? jeton.replace(Nokogiri::HTML5.fragment(html)) : jeton.remove
    end
    fragment
  end

  def self.motif = /<(?:#{(EditeurRiche::REFUSEES + [ TAG ]).join("|")})\b/i
end
