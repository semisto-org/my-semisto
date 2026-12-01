require "test_helper"

# Le cliquet du REPLI de la barre d'outils Trix — #604.
#
# Un test d'intégration ne voit pas un débordement visuel, et celui-ci était
# doublement invisible : il est INTERNE à la colonne de l'éditeur — il ne pousse
# pas le document, donc les trois oracles de `script/visual_capture.rb`
# (`scrollX`, `docScrollWidth`, `innerWidth`) restaient verts pendant que le
# trombone était tranché net par le bord. Il a vécu des mois pour cette raison.
#
# Ce fichier épingle donc la RÈGLE, pas le pixel : la rangée de boutons se
# replie (`flex-wrap: wrap`) et ne défile pas. Le pixel, lui, est prouvé une
# fois, à la main, par capture aux deux viewports — c'est le rôle de la PR.
#
# Deux portes, parce que la règle peut tomber de deux façons :
#   1. on la retire de la feuille ;
#   2. on la laisse en place mais une feuille chargée PLUS TARD rétablit le
#      `nowrap` de Trix. Les deux sélecteurs ont la même spécificité — seul
#      l'ordre de chargement tranche, et cet ordre n'est écrit nulle part : il
#      tombe de l'ordre alphabétique des fichiers que `stylesheet_link_tag :app`
#      balaie. Renommer une feuille suffirait à rendre la correction muette,
#      sans qu'aucune ligne de CSS ne change. La seconde porte ferme ça.
class TrixToolbarRepliLintTest < ActiveSupport::TestCase
  FEUILLES  = Rails.root.join("app/assets/stylesheets")
  POSEUSE   = "application"                      # la feuille qui porte le repli
  RANGEE    = "trix-toolbar .trix-button-row"
  COMMENTAIRE = %r{/\*.*?\*/}m

  # L'ordre RÉEL de chargement, tel que le navigateur le reçoit. On ne le
  # suppose pas — on le demande à l'aide même que rendent les gabarits.
  def feuilles_dans_l_ordre
    ApplicationController.helpers.stylesheet_link_tag(:app)
      .scan(%r{/assets/([a-z_]+)-\h+\.css})
      .flatten
  end

  # Toutes les déclarations attachées à ce sélecteur dans la feuille, mises
  # bout à bout — une règle peut être écrite deux fois, dont une sous `@media`.
  # Les commentaires sont retirés d'abord : l'en-tête de `application.css`
  # RACONTE le `nowrap` de Trix pour dire qu'on le remplace, et une prose qui
  # cite une valeur n'en applique aucune.
  def declarations(feuille, selecteur)
    fichier = FEUILLES.join("#{feuille}.css")
    return nil unless fichier.exist?

    fichier.read.gsub(COMMENTAIRE, "")
      .scan(/(?:\A|[{};])\s*#{Regexp.escape(selecteur)}\s*\{([^{}]*)\}/m)
      .flatten.join("\n").presence
  end

  test "la rangée de boutons de Trix se replie au lieu de déborder de sa colonne" do
    bloc = declarations(POSEUSE, RANGEE)

    assert bloc, <<~MSG
      Aucune règle `#{RANGEE}` dans app/assets/stylesheets/#{POSEUSE}.css.
      Trix pose sa rangée en `flex-wrap: nowrap` + `overflow-x: auto` : sans ce
      remplacement, les derniers boutons (trombone, annuler, refaire) sortent de
      la colonne de l'éditeur et sont coupés net — 3 à 4 boutons perdus à 390 px.
    MSG

    assert_match(/flex-wrap:\s*wrap\b/, bloc, <<~MSG)
      `#{RANGEE}` doit porter `flex-wrap: wrap`.
      C'est LA propriété qui ferme #604 : une barre qui se replie ne coupe rien.
    MSG

    refute_match(/overflow-x:\s*(?:auto|scroll)\b/, bloc, <<~MSG)
      `#{RANGEE}` ne doit pas défiler horizontalement.
      macOS masque ses barres de défilement jusqu'au geste : un `overflow-x`
      défilant ne laisse à l'écran qu'un bouton tranché, sans le moindre signe
      qu'il y a une suite — c'est exactement le défaut de #604. Cette barre se
      replie ; si elle devait un jour défiler, l'affordance serait à dessiner.
    MSG
  end

  test "aucune feuille chargée après elle ne rétablit le nowrap de Trix" do
    ordre = feuilles_dans_l_ordre
    rang  = ordre.index(POSEUSE)

    assert rang, <<~MSG
      `#{POSEUSE}.css` ne figure plus parmi les feuilles rendues par
      `stylesheet_link_tag :app` (#{ordre.join(", ")}) : la règle du repli
      n'atteint plus le navigateur.
    MSG

    fautives = ordre.drop(rang + 1).select do |feuille|
      declarations(feuille, RANGEE).to_s.match?(/flex-wrap:\s*nowrap\b/)
    end

    assert_empty fautives, <<~MSG
      Ces feuilles sont chargées APRÈS #{POSEUSE}.css et y rétablissent le
      `nowrap` de Trix, à spécificité égale : #{fautives.join(", ")}.
      L'ordre de chargement est alphabétique (`stylesheet_link_tag :app` balaie
      app/assets/stylesheets) — remède : écrire le repli dans la feuille qui
      gagne, ou remonter la règle fautive.
    MSG
  end
end
