require "test_helper"

# ISC-887 (#1034) — LE BOUTON « BOOSTER » EST LE MÊME PARTOUT.
#
# Michael, 2026-09-02 : « Le bouton "Booster" doit être identique partout dans
# l'app. Il me semble avoir vu plusieurs versions. » Il avait raison, et le
# relevé donnait pire que plusieurs habillages : trois libellés dans les locales
# et DEUX COMPORTEMENTS — les pages Document, Fichier et Lien externe postaient
# un 🙌 figé par un `button_to`, sans composeur, sans emojis rapides, sans
# avatar du booster, sans retrait.
#
# Ce banc est le `rg` sans reste, exécutable : il compte le balisage de boost
# qui vit HORS des partials partagés, et il refuse qu'il repousse.
class BoostUniqueLintTest < ActiveSupport::TestCase
  PARTIALS = %w[
    app/views/shared/_boost_bar.html.erb
    app/views/shared/_boost_composer.html.erb
  ].freeze

  # LE REGISTRE DES RÉACTIONS, qui n'est PAS le registre du bouton « Booster ».
  # Ces quatre vues touchent des boosts sans porter de déclencheur « Booster » —
  # chacune pour une raison nommée, et l'inventaire est fermé : un cinquième
  # fichier fait rougir ce banc.
  #
  # · `campfire_lines/_line` · `ping_messages/_message` — le geste y est une
  #   GRILLE DE RÉACTION dans le menu ···, dans le registre du chat (pastille
  #   `bg-loam-900/5`, avatar du réacteur). Leurs objets ne sont d'ailleurs PAS
  #   des recordings : une ligne de chat et un message de ping ont leurs propres
  #   modèles et leurs propres routes (`boost_campfire_campfire_line_path`,
  #   `boost_ping_ping_message_path`). Le partial partagé, qui poste sur
  #   `boosts_path` avec un `recording_id`, ne peut pas les servir.
  # · `shared/_comment_line` · `shared/_comment_menu` — même registre, décidé en
  #   #597/#739 : une ligne de commentaire se réagit depuis son ···, elle ne
  #   porte aucun bouton « Booster ». Ce n'est donc pas une seconde forme du
  #   bouton : c'est une autre affordance, pour une autre densité.
  # · `boosts/index` — l'écran « Mes boosts » est une LISTE de boosts reçus
  #   (`boost-badge`), sans déclencheur (#1040).
  REGISTRE_DES_REACTIONS = %w[
    app/views/campfire_lines/_line.html.erb
    app/views/ping_messages/_message.html.erb
    app/views/shared/_comment_line.html.erb
    app/views/shared/_comment_menu.html.erb
    app/views/boosts/index.html.erb
  ].freeze

  test "aucun balisage de boost hors des partials partagés et du registre des réactions" do
    coupables = Dir.glob(Rails.root.join("app/views/**/*.erb")).filter_map do |chemin|
      relatif = Pathname(chemin).relative_path_from(Rails.root).to_s
      next if PARTIALS.include?(relatif) || REGISTRE_DES_REACTIONS.include?(relatif)

      source = File.read(chemin)
      # Le balisage de boost, c'est : poster un boost, ou en retirer un.
      next unless source.match?(/boosts_path\(|boost_path\(/)

      relatif
    end

    assert_empty coupables, <<~MSG
      Ces vues écrivent leur propre balisage de boost au lieu de rendre
      `shared/boost_bar` : #{coupables.join(", ")}.
      Un bouton identique partout ne le reste que s'il n'existe qu'à un endroit.
    MSG
  end

  # Le DÉCLENCHEUR, lui, n'a aucune exception : il n'existe qu'au composeur.
  test "le composeur n'est rendu que par la barre partagée" do
    appelants = Dir.glob(Rails.root.join("app/views/**/*.erb")).select do |chemin|
      File.read(chemin).include?(%(render "shared/boost_composer"))
    end.map { |c| Pathname(c).relative_path_from(Rails.root).to_s }

    assert_equal [ "app/views/shared/_boost_bar.html.erb" ], appelants,
      "un écran qui rendrait le composeur en direct pourrait lui redonner une forme à lui"
  end

  test "le déclencheur porte la forme canonique par DÉFAUT, pas par recopie" do
    composeur = File.read(Rails.root.join("app/views/shared/_boost_composer.html.erb"))

    assert_match "bg-humus-50", composeur, "pilule à fond crème"
    assert_match "text-humus-700", composeur, "texte brun foncé"
    assert_match "ui.booster_x", composeur, "le libellé nomme la personne"

    appelants = Dir.glob(Rails.root.join("app/views/**/*.erb")).reject { |c| c.include?("_boost_composer") }
    surcharges = appelants.select { |c| File.read(c).match?(/boost_composer[^%]*summary_class:/) }
    assert_empty surcharges.map { |c| Pathname(c).relative_path_from(Rails.root).to_s },
      "aucun écran ne redécrit l'habillage : le défaut du partial EST la forme"
  end

  test "les trois libellés d'avant ont fondu en un seul" do
    assert_nil I18n.t("ui.booster", default: nil), "« 🙌 Booster » n'existe plus"
    assert_nil I18n.t("ui.boost_open", default: nil), "« 🚀 Booster » non plus"
    assert_equal "Booster Michael", I18n.t("ui.booster_x", name: "Michael")
  end

  # ── ISC-886 — la règle de survol des liens ────────────────────────────────
  #
  # Le défaut : « Nouveau projet » (`bg-brand-600 text-white hover:bg-brand-700`)
  # devenait BLEU ET SOULIGNÉ au survol. La cause n'était pas dans le bouton mais
  # dans la règle d'interface de #885, écrite hors `@layer` — donc gagnante
  # contre les utilitaires, par conception — dont la liste d'exceptions ne
  # couvrait pas les boutons pleins écrits en utilitaires.
  #
  # Ce banc épingle l'exception : elle ne se retouche pas en silence.
  test "ISC-886 : la règle de survol des liens épargne les liens à encre blanche" do
    css = File.read(Rails.root.join("app/assets/tailwind/application.css"))
    regle = css[/^a:not\(\[role="menuitem"\].*?:hover,$/m]
    assert regle, "la règle de survol de #885 est toujours là"
    assert_match '[class*="text-white"]', regle,
      "un lien qui déclare son encre BLANCHE est posé sur un aplat plein : le repeindre est toujours faux"
    bloc = css[/^a:not\(\[role="menuitem"\].*?\}/m].to_s
    assert_no_match(/!important/, bloc, "la cause est traitée, pas couverte")
  end

  # Le défaut était GÉNÉRIQUE, et c'est ce qui justifie de le corriger à la
  # règle plutôt qu'au bouton. Ce banc recense les boutons pleins écrits en
  # `link_to` — 24 au relevé du 2026-09-03 — et prouve qu'ils portent TOUS le
  # tell que l'exception attrape. C'est la liste jointe à la PR, tenue à jour par
  # le test plutôt que par un `rg` recopié à la main.
  #
  # Le fond plein se lit sur le jeton NU (`bg-brand-600`), jamais sur une
  # variante : `hover:bg-brand-600` est une pastille qui devient pleine au
  # survol, et elle porte alors `hover:text-white` — que `[class*=…]` attrape
  # aussi, c'est justement pourquoi l'exception est écrite en sous-chaîne.
  SOLIDE = /(?<![-:\w])bg-(?:brand|success|danger|humus|pole)-(?:600|700|800|900)\b/

  test "ISC-886 : tous les liens à fond plein de l'app portent le tell qui les protège" do
    pleins = []
    nus = []

    Dir.glob(Rails.root.join("app/views/**/*.erb")).sort.each do |chemin|
      source = File.read(chemin)
      relatif = Pathname(chemin).relative_path_from(Rails.root).to_s

      source.to_enum(:scan, /link_to\b/).each do
        debut = Regexp.last_match.begin(0)
        # La portée d'UN appel : de `link_to` jusqu'au prochain, borne à 600
        # caractères. Sans elle, un `bg-brand-600` posé sur le `<div>` d'à côté
        # se ferait passer pour la classe du lien — c'est exactement l'erreur
        # qu'un premier jet de ce banc a commise, et qui nommait 44 fichiers
        # innocents.
        portee = source[debut, 600]
        portee = portee[0, portee.index("link_to", 7) || portee.length]
        classes = portee.scan(/class:\s*"([^"]*)"/).flatten.join(" ")
        next unless classes.match?(SOLIDE)

        pleins << relatif
        nus << "#{relatif} — #{classes[0, 80]}" unless classes.include?("text-white")
      end
    end

    assert_operator pleins.size, :>=, 20,
      "le relevé compte au moins une vingtaine de boutons pleins ; s'il n'en voit plus, c'est le banc qui a cassé"
    assert_empty nus, <<~MSG
      Ces liens portent un fond plein SANS déclarer `text-white` : la règle de
      survol de #885 les repeindra en bleu souligné, et l'exception ne les
      attrape pas.
      #{nus.join("\n")}
    MSG
  end
end
