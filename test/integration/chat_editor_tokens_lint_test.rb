require "test_helper"

# Le cliquet des TOKENS de l'éditeur riche du chat — #597.
#
# Les deux cliquets existants (`echelle_visuelle_lint_test`,
# `trait_unique_lint_test`) ne balaient que `app/views/**/*.erb`. L'habillage de
# Lexxy, lui, vit dans une FEUILLE DE STYLE : leur jaune — filet
# `rgb(233,182,15)` sur fond `rgb(252,249,231)`, relevé sur leur barre le
# 2026-08-03 — pouvait donc y être recopié sans qu'aucune porte ne bronche. Vécu
# pendant l'écriture de cette issue : l'anti-sonde qui posait leur jaune dans le
# CSS ne faisait rougir AUCUN test, alors que l'anti-sonde qui posait un libellé
# anglais dans la vue en faisait rougir un. Ce fichier ferme cette moitié-là.
#
# La règle : dans `chat_editor.css`, une couleur et une ombre s'écrivent par un
# token (`var(--color-*)`, `var(--shadow-*)`), jamais en dur. « Notre identité,
# leur géométrie » : les nombres de Basecamp se recopient, leurs couleurs jamais.
class ChatEditorTokensLintTest < ActiveSupport::TestCase
  FEUILLE = Rails.root.join("app/assets/stylesheets/chat_editor.css")

  # Les commentaires sont retirés AVANT de compter — la leçon du cliquet voisin,
  # qui prenait la référence d'issue « #578 » pour une couleur hexadécimale. Ici
  # l'en-tête du fichier CITE leur jaune pour dire qu'on ne le prend pas : une
  # couleur nommée en prose n'en peint aucune.
  COMMENTAIRE = %r{/\*.*?\*/}m

  # Une couleur écrite à la main : hex, `rgb(...)`, `hsl(...)`, ou un mot-clé de
  # couleur nommée qu'on pourrait glisser à la place d'un token.
  COULEUR_EN_DUR = /#\h{3,8}\b|\brgba?\(|\bhsla?\(|\boklch\(/

  test "aucune couleur n'est écrite à la main dans la feuille de l'éditeur de chat" do
    regles = File.read(FEUILLE).gsub(COMMENTAIRE, "")
    fautives = regles.lines.filter_map { |l| l.strip if l.match?(COULEUR_EN_DUR) }

    assert_empty fautives, <<~MSG
      Couleur en dur dans app/assets/stylesheets/chat_editor.css :
        #{fautives.join("\n  ")}
      Remède : passer par un token (`var(--color-loam-100)`, `var(--color-white)`,
      `var(--shadow-modal)`). Leur filet est `rgb(233,182,15)` sur fond
      `rgb(252,249,231)` — c'est LEUR jaune, il n'entre pas ici.
    MSG
  end

  # Le pendant positif : la feuille DOIT s'appuyer sur les tokens, sinon le test
  # ci-dessus resterait vert sur un fichier vidé de toute couleur.
  test "la feuille habille bien Lexxy avec nos tokens" do
    regles = File.read(FEUILLE).gsub(COMMENTAIRE, "")

    assert_match(/--lexxy-color-ink:\s*var\(--color-loam-800\)/, regles,
      "les variables de Lexxy doivent être remappées sur la palette Loam")
    assert_operator regles.scan(/var\(--color-[a-z]+-?\d*\)/).size, :>=, 15,
      "une feuille sans tokens n'habille rien"
  end
end
