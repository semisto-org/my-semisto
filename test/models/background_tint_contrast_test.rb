require "test_helper"

# #894 — le CONTRASTE de chaque teinte, MESURÉ.
#
# L'issue le dit et c'est la bonne exigence : « ne pas juger à l'œil ». Une
# palette « claire » choisie au jugé dérive à la première teinte ajoutée par
# quelqu'un qui trouve la sienne jolie — et la personne qui en pâtit n'est pas
# celle qui l'a choisie.
#
# On calcule donc le rapport de contraste WCAG 2.1 (luminance relative,
# linéarisation sRGB) entre chaque teinte et les couleurs que l'app pose PAR
# DESSUS : le texte courant, le texte fort, et le blanc des surfaces.
class BackgroundTintContrastTest < ActiveSupport::TestCase
  # #1037 — la formule a déménagé dans un helper partagé : la barre latérale la
  # réclame elle aussi depuis qu'elle est blanche, et deux copies auraient
  # divergé. Les seuils et les cas de ce cliquet-ci n'ont pas bougé.
  include WcagContrastHelper

  # Les couleurs de l'app, relevées dans `app/assets/tailwind/application.css`.
  CURRENT_TEXT = "#332d25".freeze # --color-loam-700, la couleur du body
  STRONG_TEXT    = "#1b1712".freeze # --color-loam-900, titres et libellés
  SURFACE       = "#ffffff".freeze # les cartes, panneaux et champs

  # AA exige 4,5:1 pour le texte courant. On se donne une marge et on exige 7:1
  # (le seuil AAA) : la teinte est un CONFORT, elle n'a aucune raison de
  # consommer le budget d'accessibilité de l'app.
  TEXT_THRESHOLD = 7.0
  # Contre une surface blanche, il ne s'agit pas de lisibilité mais de
  # PERCEPTIBILITÉ : la carte doit se détacher du fond. 1,03:1 est faible par
  # construction — ce sont des teintes pâles — mais un fond qui rendrait le blanc
  # invisible effacerait la structure de la page.
  SURFACE_THRESHOLD = 1.03

  test "l'échelle de contraste est juste — vérifiée sur des couples connus" do
    # Sans ce cas, une erreur dans la formule rendrait tous les autres verts.
    assert_equal 21.0, contraste("#000000", "#ffffff")
    assert_equal 1.0, contraste("#777777", "#777777")
  end

  test "chaque teinte de la palette reste lisible sous le texte de l'app" do
    statement = User::BACKGROUND_TINTS.map do |key, color|
      current = contraste(color, CURRENT_TEXT)
      strong    = contraste(color, STRONG_TEXT)

      assert_operator current, :>=, TEXT_THRESHOLD,
        "teinte « #{key} » (#{color}) : #{current}:1 sous le texte courant, seuil #{TEXT_THRESHOLD}"
      assert_operator strong, :>=, TEXT_THRESHOLD,
        "teinte « #{key} » (#{color}) : #{strong}:1 sous le texte fort, seuil #{TEXT_THRESHOLD}"

      [ key, color, current, strong ]
    end

    # Le relevé, imprimé : c'est ce qui va dans la PR, et il vient du calcul —
    # pas d'un tableau recopié à la main qui se désynchronise au premier ajout.
    puts "\n  teinte    hex       vs texte  vs fort"
    statement.each { |key, hex, c, f| puts format("  %-9s %-9s %6.2f:1 %6.2f:1", key, hex, c, f) }
  end

  test "chaque teinte laisse les surfaces blanches se détacher du fond" do
    User::BACKGROUND_TINTS.each do |key, color|
      gap = contraste(color, SURFACE)
      assert_operator gap, :>=, SURFACE_THRESHOLD,
        "teinte « #{key} » (#{color}) : #{gap}:1 contre une carte blanche — la structure s'efface"
    end
  end

  # Le filet contre la dérive : une teinte SOMBRE ajoutée un jour « parce qu'elle
  # est belle ». Elle passerait peut-être le contraste (du texte clair sur fond
  # sombre contraste très bien) — mais toute l'app est bâtie sur des surfaces
  # blanches et du texte foncé. La palette doit rester CLAIRE, pas seulement
  # contrastée.
  # ── #1030 — LA PASTILLE DE PROJET COLORÉE PAR SON PÔLE ─────────────────────
  #
  # Le résumé de l'activité pose le nom d'un projet sur le fond doux de son pôle,
  # et l'écrit avec l'encre du pôle. C'est le vocabulaire déjà en place
  # (`my_tasks/_group`) — et il est ILLISIBLE pour deux des quatre pôles : mangue
  # (#ef9b0d) sur son propre fond à 12 % mesure 2,03:1, très loin des 4,5:1 d'AA.
  # `DashboardHelper#pole_ink` assombrit donc l'encre jusqu'à ce que le rapport
  # passe. Ici on RE-MESURE le résultat, avec la formule de ce fichier — pas avec
  # celle du helper, sinon le test ne prouverait que sa propre cohérence.
  BADGE_THRESHOLD = 4.5

  test "l'encre de chaque pôle reste lisible sur le fond doux de sa pastille" do
    help = Class.new { include DashboardHelper }.new

    statement = DashboardHelper::POLE_HEX.merge("aucun" => "#5b5781").map do |key, tint|
      background = help.flatten_on_white(tint, DashboardHelper::PILL_ALPHA)
      ink = help.readable_ink(tint)
      measure = contraste(ink, background)

      assert_operator measure, :>=, BADGE_THRESHOLD,
        "pôle « #{key} » : #{measure}:1 entre l'encre #{ink} et le fond #{background}, seuil #{BADGE_THRESHOLD}"
      [ key, tint, ink, background, measure, contraste(tint, background) ]
    end

    puts "\n  pôle       teinte    encre     fond      lu      (brut)"
    statement.each { |c, t, e, f, m, raw| puts format("  %-10s %-9s %-9s %-9s %5.2f:1 %5.2f:1", c, t, e, f, m, raw) }
  end

  # Et l'encre reste RECONNAISSABLE : assombrir jusqu'au noir passerait le
  # contraste en effaçant l'information — la pastille dirait le pôle par son fond
  # seul, et deux pôles voisins deviendraient indiscernables au premier coup
  # d'œil sur une pastille pâle.
  test "l'encre assombrie garde la teinte de son pôle" do
    help = Class.new { include DashboardHelper }.new

    DashboardHelper::POLE_HEX.each do |key, tint|
      ink = help.readable_ink(tint)
      assert_operator luminance(ink), :>, 0.005,
        "pôle « #{key} » : l'encre #{ink} est virtuellement noire, la couleur ne dit plus rien"
    end
  end

  test "aucune teinte de la palette n'est sombre" do
    User::BACKGROUND_TINTS.each do |key, color|
      assert_operator luminance(color), :>=, 0.80,
        "teinte « #{key} » (#{color}) : trop sombre pour une app à surfaces blanches"
    end
  end
end
