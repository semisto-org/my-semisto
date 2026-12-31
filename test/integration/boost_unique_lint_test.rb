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
  # Ces vues touchent des boosts sans porter de déclencheur « Booster »:
  # chacune pour une raison nommée, et l'inventaire est fermé : un nouveau
  # fichier fait rougir ce banc.
  #
  # · `shared/_comment_line` · `shared/_comment_menu` — même registre, décidé en
  #   #597/#739 : une ligne de commentaire se réagit depuis son ···, elle ne
  #   porte aucun bouton « Booster ». Ce n'est donc pas une seconde forme du
  #   bouton : c'est une autre affordance, pour une autre densité.
  # · `boosts/index` — l'écran « Mes boosts » est une LISTE de boosts reçus
  #   (`boost-badge`), sans déclencheur (#1040).
  REGISTRE_DES_REACTIONS = %w[
    app/views/shared/_comment_line.html.erb
    app/views/shared/_comment_menu.html.erb
    app/views/boosts/index.html.erb
  ].freeze

  test "aucun balisage de boost hors des partials partagés et du registre des réactions" do
    offenders = Dir.glob(Rails.root.join("app/views/**/*.erb")).filter_map do |path|
      relative = Pathname(path).relative_path_from(Rails.root).to_s
      next if PARTIALS.include?(relative) || REGISTRE_DES_REACTIONS.include?(relative)

      source = File.read(path)
      # Le balisage de boost, c'est : poster un boost, ou en retirer un.
      next unless source.match?(/boosts_path\(|boost_path\(/)

      relative
    end

    assert_empty offenders, <<~MSG
      Ces vues écrivent leur propre balisage de boost au lieu de rendre
      `shared/boost_bar` : #{offenders.join(", ")}.
      Un bouton identique partout ne le reste que s'il n'existe qu'à un endroit.
    MSG
  end

  # Le DÉCLENCHEUR, lui, n'a aucune exception : il n'existe qu'au composeur.
  test "le composeur n'est rendu que par la barre partagée" do
    callers = Dir.glob(Rails.root.join("app/views/**/*.erb")).select do |path|
      File.read(path).include?(%(render "shared/boost_composer"))
    end.map { |c| Pathname(c).relative_path_from(Rails.root).to_s }

    assert_equal [ "app/views/shared/_boost_bar.html.erb" ], callers,
      "un écran qui rendrait le composeur en direct pourrait lui redonner une forme à lui"
  end

  test "le déclencheur porte la forme canonique par DÉFAUT, pas par recopie" do
    composer = File.read(Rails.root.join("app/views/shared/_boost_composer.html.erb"))

    assert_match "bg-humus-50", composer, "pilule à fond crème"
    assert_match "text-humus-700", composer, "texte brun foncé"
    assert_match "ui.booster_x", composer, "le libellé nomme la personne"

    callers = Dir.glob(Rails.root.join("app/views/**/*.erb")).reject { |c| c.include?("_boost_composer") }
    overrides = callers.select { |c| File.read(c).match?(/boost_composer[^%]*summary_class:/) }
    assert_empty overrides.map { |c| Pathname(c).relative_path_from(Rails.root).to_s },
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
    rule = css[/^a:not\(\[role="menuitem"\].*?:hover,$/m]
    assert rule, "la règle de survol de #885 est toujours là"
    assert_match '[class*="text-white"]', rule,
      "un lien qui déclare son encre BLANCHE est posé sur un aplat plein : le repeindre est toujours faux"
    block = css[/^a:not\(\[role="menuitem"\].*?\}/m].to_s
    assert_no_match(/!important/, block, "la cause est traitée, pas couverte")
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
    full = []
    bare = []

    Dir.glob(Rails.root.join("app/views/**/*.erb")).sort.each do |path|
      source = File.read(path)
      relative = Pathname(path).relative_path_from(Rails.root).to_s

      source.to_enum(:scan, /link_to\b/).each do
        start = Regexp.last_match.begin(0)
        # La portée d'UN appel : de `link_to` jusqu'au prochain, borne à 600
        # caractères. Sans elle, un `bg-brand-600` posé sur le `<div>` d'à côté
        # se ferait passer pour la classe du lien — c'est exactement l'erreur
        # qu'un premier jet de ce banc a commise, et qui nommait 44 fichiers
        # innocents.
        reach = source[start, 600]
        reach = reach[0, reach.index("link_to", 7) || reach.length]
        classes = reach.scan(/class:\s*"([^"]*)"/).flatten.join(" ")
        next unless classes.match?(SOLIDE)

        full << relative
        bare << "#{relative} — #{classes[0, 80]}" unless classes.include?("text-white")
      end
    end

    assert_operator full.size, :>=, 20,
      "le relevé compte au moins une vingtaine de boutons pleins ; s'il n'en voit plus, c'est le banc qui a cassé"
    assert_empty bare, <<~MSG
      Ces liens portent un fond plein SANS déclarer `text-white` : la règle de
      survol de #885 les repeindra en bleu souligné, et l'exception ne les
      attrape pas.
      #{bare.join("\n")}
    MSG
  end
end
