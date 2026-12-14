require "test_helper"

# L'écran Rapports, comparé au leur le 2026-08-02.
#
# Leur « Mission Control » (« See how the needle is moving on your projects »)
# montre une carte par projet dont quelqu'un a donné des nouvelles : la jauge, le
# libellé (« On track ») et « Updated Jun 25 ».
#
# Chez nous, deux sections existaient et ne DISAIENT rien :
#
#   - Mission Control listait les 9 projets, chacun suivi d'un « — ». Un tiret ne
#     dit ni que personne n'a donné de nouvelles, ni qu'on peut en donner.
#   - Hilltop View, quand il n'y a aucune colline suivie, affichait la MÊME
#     phrase que l'état plein (« Tous les Hill Charts mis à jour ces 90 derniers
#     jours ») suivie de rien : on lisait une promesse et on voyait un vide, sans
#     savoir si c'était cassé ou vide.
class ReportsBlankStatesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # MASQUAGE du 2026-08-03 — Mission Control part avec la jauge de santé qui
  # l'alimente (décision Michael). Une synthèse d'une donnée que plus personne ne
  # peut poser n'afficherait que « Pas de nouvelles » sur toutes ses lignes.
  #
  # Le tri « du plus inquiétant au plus tranquille, sans-nouvelles en dernier »
  # reste écrit dans `ReportsController#mission_control_rows` et n'est plus
  # exercé par aucun test tant que la section dort : c'est le prix assumé du
  # masquage, et il est dit ici plutôt que constaté six mois plus tard.
  test "Mission Control est masqué, même quand des aiguilles existent" do
    calme = Project.create!(hub: @hub, name: "Aaa calme", kind: "circle", creator: @user)
    calme.needle_updates.create!(person: @user, status: "on_track")
    alerte = Project.create!(hub: @hub, name: "Zzz alerte", kind: "circle", creator: @user)
    alerte.needle_updates.create!(person: @user, status: "concerned")

    get reports_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=mission-control]", 0
    assert_select "[data-testid=mission-control-row]", 0
    assert_select "[data-testid=needle-status]", 0
    assert_select "[data-testid=needle-missing]", 0
    assert_no_match(/#{Regexp.escape(I18n.t("ui.mission_control_sante_des_projets"))}/, response.body,
      "le titre de section ne doit pas rester seul au-dessus du vide")
  end

  test "Hilltop vide dit POURQUOI il est vide, pas la légende de l'état plein" do
    Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)

    get reports_path(ancienne: 1)

    assert_select "[data-testid=hilltop-blank]", 1 do |noeuds|
      assert_equal I18n.t("ui.hilltop_blank"), noeuds.first.text.strip
    end
    assert_no_match I18n.t("ui.hilltop_window"), response.body,
      "la légende de l'état plein ne doit pas tenir lieu d'état vide"
  end

  test "Hilltop peuplé montre ses collines et sa légende" do
    projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    projet.project_memberships.create!(user: @user)
    todoset = projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: projet, creator: @user, parent: todoset,
                               recordable: Todolist.new(tracked_on_hill: true, hill_position: 40),
                               title: "Préparer le verger")
    Recording.compose!(bucket: projet, creator: @user, parent: liste,
                       recordable: HillChartSnapshot.new(positions: { liste.id.to_s => 40 }), title: "Point")

    get reports_path(ancienne: 1)

    assert_select "[data-testid=hilltop-card]", 1
    assert_select "[data-testid=hilltop-blank]", 0
    assert_match I18n.t("ui.hilltop_window"), response.body
  end
end
