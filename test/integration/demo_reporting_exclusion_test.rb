require "test_helper"

# #893 — la ligne de partage, vérifiée sur les VRAIS écrans.
#
# Une activité de démonstration doit se **voir** (sinon la démo ne montre rien)
# et ne pas se **compter** (sinon elle fausse le remplissage moyen, le taux de
# présence et la recette attendue du hub). Ces deux moitiés se contredisent, et
# c'est pour ça qu'elles se testent ensemble : rendre l'une seule serait passer
# à côté du sujet.
#
# Le test passe par les écrans et non par les scopes, exprès. Un `hors_demo`
# écrit sur un scope que le contrôleur n'appelle pas ne protège rien — et c'est
# précisément ce qu'une preuve par mutation au niveau du modèle laisserait
# passer.
class DemoReportingExclusionTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @user, interface: "academio", hub: @hub)
    @hub.ensure_hq!(@user)

    @demo = @hub.projects.create!(name: "DÉMO — Cursus", kind: "academy", creator: @user,
                                  demo: true, access: "all_access", academy_status: "confirmed")
    @vraie = @hub.projects.create!(name: "Cursus 2026-2027", kind: "academy", creator: @user,
                                   access: "all_access", academy_status: "confirmed")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le reporting Academy ignore l'activité de démonstration et garde la vraie" do
    get academio_reporting_path
    assert_response :success

    # Sur les LIGNES du tableau, pas sur la page : la barre latérale liste tous
    # les projets du hub (c'est sa fonction), et chercher le nom n'importe où
    # confondrait « présent dans la navigation » et « compté dans l'agrégat ».
    noms = css_select("[data-testid=reporting-row] [data-testid=reporting-row-name]").map(&:text)

    assert_not_includes noms, @demo.name,
      "l'activité de démonstration entre dans le reporting du hub"
    assert_includes noms, @vraie.name,
      "l'activité RÉELLE a disparu du reporting : le filtre est trop large"
  end

  test "le catalogue des activités, lui, montre bien la démonstration" do
    get academio_activities_path
    assert_response :success

    assert_match(/DÉMO — Cursus/, response.body,
      "la démonstration a disparu du catalogue : la présentation ne montrerait rien")
    assert_match(/Cursus 2026-2027/, response.body)
  end

  # Le total d'heures du hub, sur l'écran Rapports. Le pointage de démonstration
  # est posé ici à la main plutôt que par le semeur : ce test doit rougir même si
  # le semeur change de contenu.
  test "le total d'heures du hub laisse dehors les heures de démonstration" do
    poser_heures(@vraie, 4.0)
    poser_heures(@demo, 11.0)

    get timesheets_report_path(from: (Date.current - 30).to_s, to: Date.current.to_s)
    assert_response :success

    assert_equal "4 h", css_select("[data-testid=total-hours]").first.text.strip,
      "des heures de démonstration sont entrées dans le total du hub"
    assert_equal "4 h", css_select("[data-testid=volunteer-hours]").first.text.strip

    # Et le projet de démonstration ne figure même pas dans la ventilation.
    lignes = css_select("[data-testid=timesheet-row]").map(&:text)
    assert lignes.none? { |l| l.include?(@demo.name) },
      "le projet de démonstration apparaît dans la ventilation des heures"
  end

  private

  def poser_heures(projet, nombre)
    projet.project_memberships.find_or_create_by!(user: @user)
    Recording.compose!(bucket: projet, creator: @user, title: "Pointage",
                       recordable: Timesheet.new(user: @user, hours: nombre,
                                                 worked_on: Date.current - 1, billable: false))
  end
end
