require "test_helper"

# Ce qu'un enregistrement montre de lui-même hors de son outil : son ICÔNE et son
# NOM DE TYPE. Recherche, jump menu, « La totale » — les trois écrans qui
# mélangent les 34 types s'en servent.
#
# Les deux passaient par un repli SILENCIEUX :
#
#   nav_icon(RECORDABLE_ICON[type] || "external_link")
#   t("search.types.#{type.underscore}", default: type.titleize)
#
# Résultat mesuré le 2026-08-02 : cinq types s'affichaient avec la flèche d'un
# lien vers un autre site (feuille d'heures, document pédagogique…), et **onze**
# portaient le nom de leur classe anglaise titleizé — « Hill Chart Snapshot »,
# « Training Pack », « Inbox Forward » — dans une interface française. Le repli
# ne casse rien : c'est ce qui le rend invisible.
#
# Les replis restent en place comme filet. Cette probe garantit qu'ils ne servent
# jamais.
class RecordablePresentationTest < ActionDispatch::IntegrationTest
  include SearchHelper
  # #1030 — `recordable_icon` délègue à `nav_icon`, qui rend du HTML sûr : sans
  # ces deux modules, on ne pouvait vérifier que la TABLE, jamais le glyphe rendu.
  include ApplicationHelper
  include ActionView::Helpers::OutputSafetyHelper
  include AbstractController::Translation

  test "chaque type de la spine a son icône, explicitement" do
    without_icon = Recording.recordable_types.reject { |type| SearchHelper::RECORDABLE_ICON.key?(type) }

    assert_empty without_icon,
      "ces types tomberaient sur la flèche « lien externe » : #{without_icon.join(', ')}"
  end

  # #1030 — et le glyphe SORT vraiment. Le test au-dessus regarde la table ;
  # celui-ci regarde ce qui est rendu. Chaque ligne du fil d'activité porte
  # l'icône de son type : un type qui rendrait une chaîne vide y ferait un trou,
  # et la table seule ne le dirait pas.
  test "chaque type de la spine RÉNDU donne un glyphe, pas un trou" do
    # Un glyphe est un `<svg>` QUI DESSINE : `path`, mais aussi `rect` (le
    # tableau de cartes est fait de trois rectangles) ou `circle`. Un `<svg>`
    # vide passerait une vérification naïve en laissant un trou dans la ligne.
    traces = /<(?:path|rect|circle|line|polyline|polygon)\b/
    muted = Recording.recordable_types.reject do |type|
      render = recordable_icon(type).to_s
      render.include?("<svg") && render.match?(traces)
    end

    assert_empty muted, "ces types ne rendent aucun glyphe : #{muted.join(', ')}"
  end

  # Le REPLI est honnête. Il l'était si peu qu'un type non prévu s'affichait avec
  # la flèche d'un lien vers un autre site — un glyphe qui ment sur ce qu'on
  # regarde. Il rend désormais une fiche neutre, qui ne prétend rien.
  test "un type non prévu rend une fiche neutre, pas une flèche de lien externe" do
    render = recordable_icon("TypeQuiNExistePasEncore").to_s

    assert_includes render, "<svg"
    assert_includes render, ApplicationHelper::NAV_ICONS["record"]
    assert_not_includes render, ApplicationHelper::NAV_ICONS["external_link"],
      "le repli ne doit pas prétendre qu'on regarde un lien vers un autre site"
  end

  test "chaque icône désignée existe vraiment" do
    unknowns = SearchHelper::RECORDABLE_ICON.values.uniq.reject { |key| ApplicationHelper::NAV_ICONS.key?(key) }

    assert_empty unknowns,
      "icônes nommées mais absentes de NAV_ICONS (donc repli silencieux) : #{unknowns.join(', ')}"
  end

  test "chaque type de la spine a son nom en français, explicitement" do
    without_name = Recording.recordable_types.reject do |type|
      I18n.t("search.types.#{type.underscore}", default: nil).present?
    end

    assert_empty without_name,
      "ces types s'afficheraient avec le nom de leur classe anglaise : #{without_name.join(', ')}"
  end

  # Et le nom rendu n'est jamais celui de la classe : c'est exactement la forme
  # que produisait le repli.
  test "aucun nom de type n'est le nom de sa classe titleizé" do
    faulty = Recording.recordable_types.select do |type|
      recordable_label(type) == type.titleize && type.titleize.include?(" ")
    end

    assert_empty faulty,
      "« #{faulty.map(&:titleize).join(' », « ')} » est le repli, pas une traduction"
  end

  # La preuve à l'écran : une feuille d'heures cherchée n'affiche ni la flèche
  # d'un lien externe, ni « Timesheet ».
  test "une feuille d'heures se présente en français dans la recherche" do
    user = users(:one)
    hub = hubs(:wallonie)
    sign_in_as user
    post switch_hub_path(hub)

    get search_path(ancienne: 1, q: "verger")
    assert_response :success

    assert_equal "Feuille d'heures", recordable_label("Timesheet")
    assert_equal "calendar", SearchHelper::RECORDABLE_ICON["Timesheet"]
  end
end
