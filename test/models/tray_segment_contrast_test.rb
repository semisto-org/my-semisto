require "test_helper"

# ISC-899 (#1036) — LE PRIX DU CHANGEMENT DE TEINTE, MESURÉ.
#
# Le sélecteur Facturable/Semos quitte l'aplat de marque pour l'encre, parce
# qu'il portait EXACTEMENT la couleur du bouton d'enregistrement posé dessous
# (`rgb(91, 87, 129)` des deux côtés, relevé au navigateur le 2026-09-02) et que
# l'œil ne séparait plus ce qui choisit de ce qui agit.
#
# Changer une couleur pour une raison d'UX est facile ; le faire sans rien
# perdre en lisibilité ne l'est pas, et c'est là que se cache la régression. La
# correction du 2026-08-21 avait justement fait passer le segment retenu de
# `brand-50` au plein parce que Michael ne le voyait pas — reprendre une teinte
# plus douce aujourd'hui rejouerait ce défaut sous couvert de le corriger.
#
# On mesure donc les trois surfaces en jeu, avec l'arithmétique WCAG partagée
# (`WcagContrastHelper`, la même que le cliquet des teintes de fond #894 et que
# les surfaces de la barre latérale #1037). Les couleurs sont LUES dans
# `application.css` : un token éclairci fait rougir ce banc, là où un chiffre
# recopié dans un commentaire se tairait.
class TraySegmentContrastTest < ActiveSupport::TestCase
  include WcagContrastHelper

  WHITESPACE = "#ffffff".freeze

  # AA exige 4,5:1 pour du texte courant. Le libellé d'un segment est court, en
  # 15 px, et il porte une décision qui coûte une ligne de facture : on tient le
  # seuil AA sans discuter, et on affiche le chiffre obtenu.
  TEXT_THRESHOLD = 4.5
  # La pastille retenue doit se DÉTACHER de la gouttière qui la porte : c'est
  # tout ce que Michael cherchait des yeux le 2026-08-21. On exige bien plus que
  # le seuil de perceptibilité d'un fond (1,03) — un état qu'on doit chercher est
  # un état qu'on lira de travers.
  BADGE_THRESHOLD = 4.0
  # Et le choix ne doit plus se confondre avec l'action. Deux aplats identiques
  # mesurent 1,00:1 l'un contre l'autre ; on exige un écart franc.
  CHOICE_VS_ACTION_THRESHOLD = 2.0

  test "les deux états du sélecteur et le bouton restent lisibles" do
    gutter = token("loam-100") # le fond de la barre — `.tn-segbar`
    ink     = token("loam-900") # la pastille retenue  — `.tn-seg:has(input:checked)`
    rest     = token("loam-500") # le libellé non retenu — `.tn-seg`
    action    = token("brand-600") # le bouton `.btn-primary`

    couples = {
      "segment RETENU : blanc sur l'encre"        => [ WHITESPACE, ink ],
      "segment au repos : loam-500 sur gouttière" => [ rest, gutter ],
      "bouton d'action : blanc sur brand-600"     => [ WHITESPACE, action ]
    }

    statement = couples.map { |what, (a, b)| [ what, a, b, contraste(a, b) ] }

    # Le relevé, IMPRIMÉ : c'est ce qui va dans la PR, et il vient du calcul.
    puts "\n  couple                                        texte     fond      écart"
    statement.each { |what, a, b, e| puts format("  %-44s %-9s %-9s %5.2f:1", what, a, b, e) }

    statement.each do |what, _a, _b, gap|
      assert_operator gap, :>=, TEXT_THRESHOLD, "#{what} : #{gap}:1 — sous AA (#{TEXT_THRESHOLD})"
    end
  end

  test "la pastille retenue se détache franchement de sa gouttière" do
    gap = contraste(token("loam-900"), token("loam-100"))
    puts format("\n  pastille retenue (loam-900) sur sa gouttière (loam-100) : %.2f:1", gap)
    assert_operator gap, :>=, BADGE_THRESHOLD,
      "le segment retenu ne se détache plus : #{gap}:1 contre #{BADGE_THRESHOLD} exigés"
  end

  test "le choix ne porte plus la couleur de l'action" do
    choice  = token("loam-900")
    action = token("brand-600")

    assert_not_equal choice, action,
      "le segment retenu et le bouton d'enregistrement repartagent la même teinte (ISC-899)"

    gap = contraste(choice, action)
    puts format("\n  segment retenu (%s) contre bouton (%s) : %.2f:1", choice, action, gap)
    assert_operator gap, :>=, CHOICE_VS_ACTION_THRESHOLD,
      "les deux aplats se ressemblent trop : #{gap}:1 contre #{CHOICE_VS_ACTION_THRESHOLD} exigés"
  end

  # Sans ce cas, une teinte changée dans la vue et pas ici laisserait le banc
  # vert sur des couleurs que plus personne n'affiche. On relit donc la feuille :
  # les quatre tokens mesurés ci-dessus sont bien ceux que le tiroir applique.
  test "les tokens mesurés sont bien ceux que la feuille applique au tiroir" do
    css = Rails.root.join("app/assets/tailwind/application.css").read

    assert_match(/\.tn-segbar\s*\{[^}]*--color-loam-100/, css, "la gouttière n'est plus `loam-100`")
    assert_match(/\.tn-seg\s*\{[^}]*--color-loam-500/, css, "le libellé au repos n'est plus `loam-500`")
    assert_match(/\.tn-seg:has\(input:checked\)\s*\{[^}]*--color-loam-900/, css,
                 "la pastille retenue n'est plus `loam-900`")
    assert_match(/\.btn-primary\s*\{[^}]*--color-brand-600/, css, "le bouton primaire n'est plus `brand-600`")
    # Et le motif que l'issue nomme : plus aucun `brand-` dans les règles du
    # segment. C'est la garde inverse — elle rougit si l'aplat de marque revient.
    segment = css[/\.tn-segbar.*?\.tn-pick/m].to_s
    assert_no_match(/--color-brand-/, segment,
                    "l'aplat de marque est revenu dans le sélecteur (ISC-899)")
  end
end
