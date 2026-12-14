# Les blocs que l'éditeur riche ne sait pas éditer (`EditeurRiche::REFUSEES` : vidéo,
# son, cadre intégré, objet, bloc dépliable, liste de définitions) mais qu'un corps
# ActionText venu de la v1 peut porter. Ils traversent l'éditeur comme des blocs
# ATOMIQUES gardés intacts, sur le modèle des pièces jointes (`CorpsRicheAvecPieces`) :
#
#   · à l'aller (`jetonner`), chaque bloc refusé de premier niveau, avec son contenu,
#     est remplacé par un jeton opaque `<bloc-garde cle="bloc:…" genre="video">`.
#     L'éditeur ne reçoit donc JAMAIS un `<iframe>` ou un `<video>` : seulement de
#     quoi afficher une étiquette ;
#   · au retour, le jeton est remplacé par le nœud d'origine, relu dans le corps DÉJÀ
#     stocké. La clé est l'empreinte du bloc stocké : un jeton inconnu, falsifié ou venu
#     d'un autre enregistrement ne retrouve rien et disparaît.
#
# Un bloc refusé BRUT (balise `<iframe>` telle quelle) revient de deux sortes de clients.
# L'écran React ne l'envoie jamais (il ne reçoit que des jetons) : pour lui, un brut est
# une injection, retirée. Un client à jeton Bearer (agent MCP, script) lit le corps BRUT
# par `GET /recordings/{id}`, corrige une faute et le renvoie : son iframe stockée doit
# survivre. La règle est donc la même pour les deux formes : un bloc brut (sa clé, calculée
# sur sa sérialisation HTML5) n'est gardé que s'il est dans l'inventaire du corps stocké,
# et un bloc brut ou un jeton ne consomme qu'un exemplaire du MÊME compteur. Brut + jeton
# du même bloc ne donnent donc qu'un exemplaire, et rien de neuf ne s'invente.
#
# La personne peut retirer ou déplacer un bloc gardé, jamais le modifier ni en créer : le
# serveur n'accepte jamais de balise refusée qui n'est pas déjà dans le corps stocké.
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

  # La réserve des exemplaires que le retour du client peut reprendre : une copie de
  # l'inventaire, que `retirer_bruts` puis `restituer` entament à tour de rôle.
  def self.reserve(blocs) = (blocs || {}).transform_values(&:dup)

  # L'union de plusieurs inventaires (une série et son occurrence : même famille) : pour
  # chaque clé, le plus grand nombre d'exemplaires d'UN des corps, jamais la somme (la
  # somme laisserait dupliquer un bloc que les deux portent).
  def self.reunir(*inventaires)
    inventaires.compact.each_with_object({}) do |inventaire, tous|
      inventaire.each { |cle, htmls| tous[cle] = htmls if htmls.size > (tous[cle]&.size || 0) }
    end
  end

  # Premier temps du retour : tout bloc refusé encore là est BRUT. Il n'est gardé que si
  # son empreinte est dans la réserve (il est alors un exemplaire du corps stocké, remis
  # tel que stocké, et la réserve en perd un) ; sinon il vient d'ailleurs et part. Les
  # blocs d'un autre espace de noms (`<svg><iframe>`, `<math>`) sont vus par `css` comme
  # les autres.
  def self.retirer_bruts(fragment, reserve = {})
    exterieurs(fragment).each do |noeud|
      html = reserve[cle_de(noeud.to_html)]&.shift
      html ? noeud.replace(Nokogiri::HTML5.fragment(html)) : noeud.remove
    end
    fragment
  end

  # Second temps, une fois les pièces jointes triées : les jetons reconnus reprennent
  # leur nœud d'origine, les autres (inconnu, falsifié, d'un autre enregistrement, ou dont
  # l'exemplaire a déjà servi) sont retirés. `reserve` : la même que `retirer_bruts`.
  def self.restituer(fragment, reserve)
    fragment.css(TAG).each do |jeton|
      html = reserve[jeton["cle"].to_s]&.shift
      html ? jeton.replace(Nokogiri::HTML5.fragment(html)) : jeton.remove
    end
    fragment
  end

  def self.motif = /<(?:#{(EditeurRiche::REFUSEES + [ TAG ]).join("|")})\b/i
end
