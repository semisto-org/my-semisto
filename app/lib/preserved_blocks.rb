# Les blocs que l'éditeur riche ne sait pas éditer (`RichEditor::REFUSED` : vidéo,
# son, cadre intégré, objet, bloc dépliable, liste de définitions) mais qu'un corps
# ActionText venu de la v1 peut porter. Ils traversent l'éditeur comme des blocs
# ATOMIQUES gardés intacts, sur le modèle des pièces jointes (`RichBodyWithAttachments`) :
#
#   · à l'aller (`tokenize_blocks`), chaque bloc refusé de premier niveau, avec son contenu,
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
module PreservedBlocks
  TAG = "bloc-garde".freeze
  KINDS = {
    "video" => "video", "audio" => "audio", "source" => "media", "iframe" => "cadre",
    "object" => "objet", "embed" => "objet", "details" => "depliable", "summary" => "depliable",
    "dl" => "definitions", "dt" => "definitions", "dd" => "definitions"
  }.freeze

  # Le bloc est-il dans un bloc refusé (donc gardé tel quel avec lui) ?
  def self.in_block?(node) = node.ancestors.any? { |a| a.element? && RichEditor::REFUSED.include?(a.name) }

  # Les blocs refusés de premier niveau d'un fragment (sans ceux qu'ils contiennent).
  def self.outer_blocks(fragment)
    fragment.css(RichEditor::REFUSED.join(",")).reject { |n| in_block?(n) }
  end

  def self.key_of(html) = "bloc:" + Digest::SHA256.hexdigest(html.to_s)

  # Ce que ce rich text porte déjà : `{ cle => [html, ...] }`, un html par exemplaire.
  # C'est la seule liste de ce qui peut revenir.
  def self.inventory(rich_text)
    source = rich_text&.body&.to_html.to_s
    return {} unless source.match?(block_pattern)

    outer_blocks(Nokogiri::HTML5.fragment(source)).each_with_object(Hash.new { |h, k| h[k] = [] }) do |node, blocks|
      html = node.to_html
      blocks[key_of(html)] << html
    end.to_h
  end

  # Remplace chaque bloc refusé de premier niveau par son jeton (le fragment est modifié).
  def self.tokenize_blocks(fragment)
    outer_blocks(fragment).each do |node|
      token = fragment.document.create_element(TAG, "cle" => key_of(node.to_html), "genre" => KINDS.fetch(node.name))
      node.replace(token)
    end
    fragment
  end

  # La réserve des exemplaires que le retour du client peut reprendre : une copie de
  # l'inventaire, que `remove_raw` puis `restituer` entament à tour de rôle.
  def self.reserve(blocks) = (blocks || {}).transform_values(&:dup)

  # L'union de plusieurs inventaires (une série et son occurrence : même famille) : pour
  # chaque clé, le plus grand nombre d'exemplaires d'UN des corps, jamais la somme (la
  # somme laisserait dupliquer un bloc que les deux portent).
  def self.gather(*inventories)
    inventories.compact.each_with_object({}) do |inventory, all|
      inventory.each { |key, htmls| all[key] = htmls if htmls.size > (all[key]&.size || 0) }
    end
  end

  # Premier temps du retour : tout bloc refusé encore là est BRUT. Il n'est gardé que si
  # son empreinte est dans la réserve (il est alors un exemplaire du corps stocké, remis
  # tel que stocké, et la réserve en perd un) ; sinon il vient d'ailleurs et part. Les
  # blocs d'un autre espace de noms (`<svg><iframe>`, `<math>`) sont vus par `css` comme
  # les autres.
  def self.remove_raw(fragment, reserve = {})
    outer_blocks(fragment).each do |node|
      html = reserve[key_of(node.to_html)]&.shift
      html ? node.replace(Nokogiri::HTML5.fragment(html)) : node.remove
    end
    fragment
  end

  # Second temps, une fois les pièces jointes triées : les jetons reconnus reprennent
  # leur nœud d'origine, les autres (inconnu, falsifié, d'un autre enregistrement, ou dont
  # l'exemplaire a déjà servi) sont retirés. `reserve` : la même que `remove_raw`.
  def self.give_back(fragment, reserve)
    fragment.css(TAG).each do |token|
      html = reserve[token["cle"].to_s]&.shift
      html ? token.replace(Nokogiri::HTML5.fragment(html)) : token.remove
    end
    fragment
  end

  def self.block_pattern = /<(?:#{(RichEditor::REFUSED + [ TAG ]).join("|")})\b/i
end
