# La mise en forme d'une ligne de chat.
#
# Leur composer porte une barre complète (lexxy) : gras, italique, barré,
# souligné, titres, surligneur, lien, citation, code, listes, tableau, filet —
# repliée derrière un bouton « A ». C'est un éditeur riche sur un champ riche.
#
# Le nôtre stocke une chaîne SIMPLE (`campfire_lines.body`), et cette chaîne est
# lue par le chatbot (écriture par jeton API), par Nova (`@nova` en expression
# régulière), par la recherche et par la diffusion Turbo. La migrer vers
# ActionText au milieu d'une boucle, sur une fonctionnalité utilisée chaque jour
# et déployée à chaque merge, serait le changement le plus risqué de toute la
# boucle pour la valeur la plus faible de la liste.
#
# Donc : un sous-ensemble appliqué AU RENDU. Le stockage ne bouge pas, personne
# en amont n'est touché, et l'on gagne ce dont on se sert vraiment dans un chat —
# insister sur un mot, citer une ligne, marquer un bout de code, cliquer un lien.
#
# Ce qui reste chez eux et pas ici, écrit plutôt que sous-entendu : titres,
# surligneur, barré/souligné, listes, tableau, filet.
module ChatFormattingHelper
  # L'ordre compte : on ÉCHAPPE d'abord, on marque ensuite. L'inverse laisserait
  # passer du HTML écrit par l'auteur du message.
  #
  # `mention_handles:` (it. 5) — les @mentions ENREGISTRÉES de la ligne (jamais
  # un re-scan de la vue : ce qui est surligné est exactement ce qui a été
  # notifié), surlignées au même registre que les pings.

  # #796 — l'extrait d'une ligne CITÉE (bandeau « en réponse à », citation dans
  # la bulle). Une ligne de chat n'a pas toujours de texte : une pièce jointe
  # seule, une note vocale seule sont des lignes valides. Sans ce repli, citer
  # l'une d'elles affichait « En réponse à Untel · » suivi de rien — un séparateur
  # orphelin qui ne dit pas à quoi l'on répond.
  def chat_line_excerpt(line, length: 80)
    texte = line.body.presence || line.rich_body&.to_plain_text.presence
    return truncate(texte.to_s.strip, length: length) if texte.present?

    return t("ui.chat_excerpt_voice_note") if line.voice_note.attached?
    return t("ui.chat_excerpt_attachment", nom: line.attachment.filename.to_s) if line.attachment.attached?

    t("ui.chat_excerpt_empty")
  end

  # `mention_people:` (2026-10-06) — handle en minuscules → personne citée, tel
  # que `recorded_mention_people` le construit. Une mention dont on connaît la
  # personne devient un lien vers sa fiche (`person_card`) ; sans lui, elle
  # reste surlignée comme avant.
  def chat_body(texte, mention_handles: [], mention_people: {})
    lignes = texte.to_s.split("\n", -1).map { |ligne| chat_line_html(ligne, mention_handles: mention_handles, mention_people: mention_people) }
    safe_join(lignes, tag.br)
  end

  # Nom complet ET prénom des mentions enregistrées, longs d'abord (le nom
  # complet gagne sur le prénom) — partagé avec le surlignage des pings.
  def recorded_mention_handles(record)
    personnes = record.mentions.map(&:mentioned_user).compact.flat_map { |u|
      name = u.composed_name.to_s # #1063 — le nom complet se compose désormais
      name.present? ? [ name, (name.split.first if name.include?(" ")) ] : [ u.email_address.split("@").first ]
    }
    # #798 — et les GROUPES cités. Le corps porte leur handle (« @jardin-foret »),
    # qu'aucun nom de personne ne matche : sans eux, une citation de groupe
    # notifiait tout un cercle en s'affichant comme du texte ordinaire — et la
    # promesse de cette méthode (« ce qui est surligné est ce qui a été notifié »)
    # devenait fausse dans le sens le plus trompeur.
    groupes = record.respond_to?(:mentioned_groups) ? record.mentioned_groups.map(&:handle) : []
    # « @canal » (2026-10-26) — il a prévenu tout le canal, il se surligne.
    canal = record.respond_to?(:mentionne_le_canal?) && record.mentionne_le_canal? ? %w[canal channel] : []
    (personnes + groupes + canal).compact_blank.uniq.sort_by { |h| -h.length }
  end

  # Les mêmes handles que ci-dessus, côté PERSONNES seulement, chacun relié à
  # qui il désigne : c'est ce qui permet à une @mention d'ouvrir la fiche de la
  # personne (2026-10-06). Les groupes n'ont pas de fiche, ils n'y sont pas.
  def recorded_mention_people(record)
    return {} unless record.respond_to?(:mentions)

    record.mentions.map(&:mentioned_user).compact.each_with_object({}) do |u, carte|
      next unless u.kind == "human"

      name = u.composed_name.to_s
      handles = name.present? ? [ name, (name.split.first if name.include?(" ")) ] : [ u.email_address.split("@").first ]
      handles.compact_blank.each { |h| carte[h.downcase] ||= u }
    end
  end

  # #1258 — LE CORPS RICHE D'UN CHAT OU D'UN PING, dont tous les liens s'ouvrent
  # dans un nouvel onglet.
  #
  # Michael, le 2026-09-16 : « Liens dans les chats et pings : toujours les
  # ouvrir dans un nouvel onglet (liens internes et externes). » Dans un chat on
  # est en conversation : cliquer un lien ne doit pas emporter le fil.
  #
  # La moitié du travail était déjà faite, et c'est ce qui rendait le trou
  # invisible : le chemin TEXTE BRUT (`chat_body` → `lien_html`) posait déjà
  # `target` et `rel` sur les URL qu'il détecte lui-même. Le corps RICHE
  # (`rich_body`, ActionText, écrit dans Lexxy depuis #597) était injecté tel
  # quel, et les `<a>` produits par la commande « lien » de la barre n'avaient ni
  # l'un ni l'autre. Deux comportements pour le même geste, selon comment le
  # message avait été écrit.
  #
  # Trois choix, écrits pour le prochain lecteur :
  #
  # 1. **Au RENDU, jamais en base.** `action_text_rich_texts` n'est pas réécrit,
  #    aucun backfill. Le HTML stocké reste celui que l'auteur a écrit — c'est
  #    lui qu'on réinjecte dans l'éditeur à l'édition (`chat_edit_prefill`), et
  #    c'est lui que lisent la recherche et l'API. Des attributs de rendu qui
  #    partiraient en base reviendraient dans l'éditeur au premier enregistrement.
  # 2. **Au SERVEUR, pas dans un contrôleur Stimulus.** Le HTML d'une ligne est
  #    DIFFUSÉ par Turbo : rendu une fois, hors requête, pour tous les abonnés.
  #    Un helper serveur donne donc aux lignes qui arrivent en direct exactement
  #    les mêmes attributs qu'au chargement — et rien ici ne dépend du lecteur,
  #    ce qui serait faux chez les autres.
  # 3. **Après l'assainissement d'ActionText, jamais avant.** On part du HTML
  #    déjà rendu et nettoyé par `ActionText::ContentHelper`, et on ne fait
  #    qu'AJOUTER des attributs sur les `<a>` du résultat : aucun HTML d'auteur
  #    n'est réintroduit.
  #
  # Le coût : un corps sans lien ne paie aucune analyse HTML — le test bon marché
  # (`include?("<a")`) sort avant Nokogiri. Un fil de cinquante lignes sans lien
  # ne parse donc rien du tout.
  def chat_rich_body(record)
    rendu = begin
      record.rich_body.to_s
    rescue StandardError => e
      # Relecture de #24 : une ligne dont le riche ne se rend pas (une pièce
      # écrite avant le tri de `PiecesRichesSures`) ne doit pas rendre tout le
      # salon illisible. On la signale et on retombe sur son texte miroir.
      Rails.error.report(e, handled: true, context: { record: "#{record.class.name}##{record.id}" })
      return chat_body(record.body.to_s, mention_handles: recorded_mention_handles(record), mention_people: recorded_mention_people(record))
    end
    # Les mentions ne sont lues que si le corps porte un « @ » : un fil sans
    # mention ne coûte pas une requête de plus (mesure dure de #1258).
    personnes = rendu.include?("@") ? recorded_mention_people(record) : {}
    canal = rendu.include?("@") && record.respond_to?(:mentionne_le_canal?) && record.mentionne_le_canal?

    # Une adresse tapée telle quelle dans le composer v2 arrive en TEXTE dans le
    # corps riche (Michael, 2026-12-23 : « si on écrit une URL, rends-la
    # cliquable ») : on la lie au rendu, comme `chat_body` le fait déjà.
    adresses = rendu.match?(URL)

    # Rien à transformer : on rend la chaîne telle quelle, sans parser (ISC-1291).
    return raw(rendu) unless rendu.include?("<a") || adresses || personnes.any? || canal

    fragment = Nokogiri::HTML4::DocumentFragment.parse(rendu)
    lier_les_adresses(fragment) if adresses
    fragment.css("a").each { |lien| ouvrir_dans_un_nouvel_onglet(lien) }
    lier_les_mentions(fragment, personnes) if personnes.any?
    surligner_le_canal(fragment) if canal
    raw(fragment.to_html)
  end

  MENTION_CLASSES = "rounded bg-brand-50 px-1 font-medium text-brand-700".freeze

  # Une @mention reliée à sa personne : un vrai lien vers sa fiche, que
  # `person_card_controller` ouvre en panneau flottant. `data-mention` le fait
  # reconnaître par `mention?` — il ne s'ouvre jamais dans un nouvel onglet.
  def mention_link_html(personne, texte)
    tag.a(texte, href: person_card_path(personne),
          class: "#{MENTION_CLASSES} hover:bg-brand-100",
          data: { mention: "", person_card: "", testid: "mention-link" }).to_s
  end

  private

  # Dans un corps riche, les @mentions sont du TEXTE (voir `mention?`) : on
  # parcourt les nœuds texte hors liens et hors code, et l'on remplace chaque
  # handle connu par le lien vers la fiche de la personne.
  def lier_les_mentions(fragment, personnes)
    # Les clés sont en minuscules : jointes à la main, car un `Regexp.union`
    # interpolé emporterait son `(?-mix:…)` et annulerait le `/i`.
    handles = personnes.keys.sort_by { |h| -h.length }.map { |h| Regexp.escape(h) }.join("|")
    motif = /(?<![\w@])(@(?:#{handles}))(?![\w'-])/i
    fragment.xpath(".//text()[not(ancestor::a) and not(ancestor::code) and not(ancestor::pre)]").each do |noeud|
      texte = noeud.text
      next unless texte.match?(motif)

      html = texte.split(motif).each_with_index.map { |morceau, i|
        personne = personnes[morceau.delete_prefix("@").downcase] if i.odd?
        personne ? mention_link_html(personne, morceau) : ERB::Util.html_escape(morceau).to_s
      }.join
      noeud.replace(Nokogiri::HTML4::DocumentFragment.parse(html))
    end
  end

  # Les adresses écrites en texte (hors liens, hors code) deviennent des liens,
  # avec le même `lien_html` que le chemin texte brut. Le texte d'un nœud est
  # déjà désassaini par Nokogiri : chaque morceau est ré-échappé avant d'être
  # reposé, si bien qu'aucun HTML d'auteur ne revient.
  def lier_les_adresses(fragment)
    fragment.xpath(".//text()[not(ancestor::a) and not(ancestor::code) and not(ancestor::pre)]").each do |noeud|
      texte = noeud.text
      next unless texte.match?(URL)

      html = texte.split(/(#{URL})/).each_with_index.map { |morceau, i|
        i.odd? ? lien_html(ERB::Util.html_escape(morceau)) : ERB::Util.html_escape(morceau).to_s
      }.join
      noeud.replace(Nokogiri::HTML4::DocumentFragment.parse(html))
    end
  end

  # « @canal » n'a pas de fiche : il se surligne au registre des mentions.
  def surligner_le_canal(fragment)
    motif = CampfireLine::CANAL
    fragment.xpath(".//text()[not(ancestor::a) and not(ancestor::code) and not(ancestor::pre)]").each do |noeud|
      texte = noeud.text
      next unless texte.match?(motif)

      html = texte.split(/(?<![\w@])(@(?:canal|channel))(?![\w'-])/i).each_with_index.map { |morceau, i|
        i.odd? ? tag.span(morceau, class: MENTION_CLASSES, data: { testid: "mention-canal" }).to_s : ERB::Util.html_escape(morceau).to_s
      }.join
      noeud.replace(Nokogiri::HTML4::DocumentFragment.parse(html))
    end
  end

  # Une @mention n'est PAS un lien de conversation : c'est une personne, et la
  # suivre reste une navigation ordinaire. Aujourd'hui le typeahead insère du
  # TEXTE (`mentions/_prompt`, `insert-editable-text`), donc aucun `<a>` de
  # mention n'existe dans un corps riche — la règle est écrite pour le jour où
  # l'un d'eux en produira un, et un test la fige pour qu'on sache que c'est
  # voulu et non oublié.
  MENTION = /(^|\s)mention(\s|$)/

  def mention?(lien)
    lien.key?("data-mention") || lien["class"].to_s.match?(MENTION)
  end

  def ouvrir_dans_un_nouvel_onglet(lien)
    return if mention?(lien)

    lien["target"] = "_blank"

    # `noopener` sur TOUS les liens : une page ouverte par `target="_blank"` ne
    # doit jamais garder la main sur l'onglet d'origine. `nofollow` seulement sur
    # l'EXTERNE — même règle que `lien_html` —, parce qu'il n'a aucun sens sur
    # une page de Terranova.
    rel = lien["rel"].to_s.split
    rel << "noopener"
    rel << "nofollow" unless lien_interne?(lien["href"])
    lien["rel"] = rel.uniq.join(" ")
  end

  # Interne = ce qui reste chez nous : une adresse relative (`/todos/42`, `#ancre`,
  # un `mailto:` qui n'a pas d'hôte) ou un hôte qui est le nôtre.
  #
  # `request` n'est PAS la source : ce helper tourne aussi hors requête, dans le
  # rendu diffusé par Turbo, où il est nul. Il sert quand il est là ; la
  # configuration fait foi le reste du temps.
  def lien_interne?(href)
    hote = URI.parse(href.to_s).host
    return true if hote.blank?

    hotes_du_hub.include?(hote.downcase.delete_prefix("www."))
  rescue URI::InvalidURIError
    false
  end

  def hotes_du_hub
    hotes = [
      ENV["CANONICAL_HOST"],
      *Adresse.hotes, # étape 8 — un lien d'avant la bascule reste interne
      Rails.application.routes.default_url_options[:host],
      ActionMailer::Base.default_url_options[:host]
    ]
    hotes << request.host if defined?(request) && request.respond_to?(:host)
    hotes.compact_blank.map { |h| h.to_s.downcase.delete_prefix("www.") }.uniq
  end

  QUOTE = /\A&gt;\s?(.*)\z/
  CODE = /`([^`]+)`/
  BOLD = /\*\*([^*]+)\*\*/
  ITALIC = /(?<![\p{L}\d_])_([^_\n]+)_(?![\p{L}\d_])/
  URL = %r{https?://[^\s<]+[^\s<.,;:!?)\]]}

  def chat_line_html(ligne, mention_handles: [], mention_people: {})
    echappee = ERB::Util.html_escape(ligne).to_s

    citation = echappee.match(QUOTE)
    echappee = citation[1] if citation

    unless mention_handles.empty?
      motif = /(?<![\w@])@(#{Regexp.union(mention_handles)})(?![\w'-])/i
      echappee = echappee.gsub(motif) do
        handle = Regexp.last_match(1)
        personne = mention_people[CGI.unescapeHTML(handle).downcase]
        personne ? mention_link_html(personne, "@#{CGI.unescapeHTML(handle)}") : "<span class=\"#{MENTION_CLASSES}\">@#{handle}</span>"
      end
    end

    marquee = echappee
      .gsub(CODE) { "<code class=\"rounded bg-loam-100 px-1 py-0.5 text-[13px]\">#{Regexp.last_match(1)}</code>" }
      .gsub(BOLD) { "<strong>#{Regexp.last_match(1)}</strong>" }
      .gsub(ITALIC) { "<em>#{Regexp.last_match(1)}</em>" }
      .gsub(URL) { |u| lien_html(u) }

    return marquee.html_safe unless citation

    # La citation garde le filet vertical de leur `insertQuoteBlock`, sans en être
    # un : une ligne, pas un bloc — c'est du chat.
    #
    # Valeurs mesurées sur leur `blockquote` le 2026-08-02 : `border-left: 3px`,
    # `padding: 4px 16px`, `margin: 8px 0`, et le texte AU MÊME TON que le corps
    # — le filet suffit à dire « ceci est cité ». Nous grisions le texte (et le
    # retrait ne faisait que 8 px) : une citation y devenait moins lisible que
    # le message qui la porte, alors que c'est souvent elle qu'on veut lire.
    tag.span(marquee.html_safe, class: "my-2 block border-l-[3px] border-loam-300 py-1 pl-4")
  end

  def lien_html(url)
    # L'URL est DÉSÉCHAPPÉE des deux côtés — `tag.a` ré-échappe le texte et
    # l'attribut une fois chacun. En lui passant la forme déjà échappée, le lien
    # s'affichait « …?a=1&amp;b=2 » à l'écran : vu en capture, pas en test, parce
    # que mon assertion ne portait que sur le `href`.
    nue = CGI.unescapeHTML(url)
    tag.a(nue, href: nue, class: "underline decoration-loam-300 underline-offset-2 hover:text-brand-700",
          target: "_blank", rel: "noopener nofollow").to_s
  end
end
