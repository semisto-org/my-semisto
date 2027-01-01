require "test_helper"

class TimesheetsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.install_tool!(kind: "reporting", name: "Reporting", creator: @user)
    # #112 — time tracking is off by default; these baseline tests exercise the
    # enabled behaviour, so switch it on here.
    @project.update!(time_tracking_enabled: true)
  end

  test "log time on a project and see it in reporting and My Timesheets" do
    assert_difference -> { Timesheet.count }, 1 do
      post project_timesheets_path(@project), params: { timesheet: { worked_on: Date.current.to_s, hours: "2.5", description: "Plantation", billable: "1" } }
    end
    # Le reporting du projet est l'écran React : la page v1, que ce banc lit, se demande en ?ancienne=1.
    assert_redirected_to project_reporting_path(@project)
    get project_reporting_path(@project, ancienne: 1)
    assert_response :success
    assert_match "Plantation", response.body
    assert_match "2.5", response.body

    get my_timesheets_path(ancienne: 1)
    assert_response :success
    assert_match "Jardin Dupont", response.body
    # #262 étendu (passe visuelle import 2026-07-07) : les heures de LIGNE aussi en
    # format FR (« 2,5 h »), pas seulement le total — plus de « 2.5 h » US.
    assert_match "2,5 h", response.body
    assert_no_match(/2\.5 h/, response.body)
  end

  # 1163 — export CSV des timesheets (parité Basecamp).
  test "les timesheets s'exportent en CSV" do
    post project_timesheets_path(@project), params: { timesheet: { worked_on: "2026-07-01", hours: "3.0", description: "Taille", billable: "1" } }

    # Le lien d'export est présent sur la page HTML.
    get my_timesheets_path(ancienne: 1, preset: "all")
    assert_select "[data-testid=timesheets-csv]", 1

    # L'export CSV renvoie un fichier CSV avec en-tête + la ligne.
    get my_timesheets_path(format: :csv, preset: "all")
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match "Date,Projet,Heures,Facturable,Hors_forfait,Kilometres,Phase,Description", response.body
    assert_match "Jardin Dupont", response.body
    assert_match "3.0", response.body
    assert_match "Taille", response.body
  end

  # ISC-1240 (#1242) — `beyond_package` EN PLUS de `billable`, pas à sa place :
  # une heure hors forfait est facturable, les deux colonnes valent « oui »
  # ensemble. Un tableur qui somme `billable` donne le même total qu'avant.
  test "l'export CSV porte la nature en trois valeurs" do
    post project_timesheets_path(@project),
         params: { timesheet: { worked_on: "2026-07-01", hours: "3.0", description: "Forfait", billable: "1" } }
    post project_timesheets_path(@project),
         params: { timesheet: { worked_on: "2026-07-02", hours: "1.0", description: "Dépassement",
                                billable: "1", beyond_package: "1" } }
    post project_timesheets_path(@project),
         params: { timesheet: { worked_on: "2026-07-03", hours: "2.0", description: "Semos", billable: "0" } }

    get my_timesheets_path(format: :csv, from: "2026-07-01", to: "2026-07-03")
    assert_response :success

    rows = CSV.parse(response.body, headers: true)
    kinds = rows.to_h { |l| [ l["Description"], [ l["Facturable"], l["Hors_forfait"] ] ] }
    assert_equal %w[oui non], kinds["Forfait"]
    assert_equal %w[oui oui], kinds["Dépassement"], "hors forfait RESTE facturable"
    assert_equal %w[non non], kinds["Semos"]
  end

  # ISC-1239 (#1242) — le Reporting du projet porte les mêmes trois totaux, et
  # la ligne dit « Facturable · hors forfait » : elle reste facturable, le
  # suffixe dit seulement qu'elle dépasse le forfait acheté.
  test "le Reporting du projet sort le hors forfait en tuile et en ligne" do
    post project_timesheets_path(@project),
         params: { timesheet: { worked_on: Date.current.to_s, hours: "2", billable: "1" } }
    post project_timesheets_path(@project),
         params: { timesheet: { worked_on: Date.current.to_s, hours: "1", billable: "1", beyond_package: "1" } }
    post project_timesheets_path(@project),
         params: { timesheet: { worked_on: Date.current.to_s, hours: "1", billable: "0" } }

    get project_reporting_path(@project, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=reporting-total-hours]", text: /4/
    assert_select "[data-testid=reporting-billable-hours]", text: /2/
    assert_select "[data-testid=reporting-beyond-package-hours]", text: /1/
    assert_select "[data-testid=reporting-volunteer-hours]", text: /1/

    kinds = css_select("[data-testid=reporting-timesheet-nature]").map { |n| n.text.strip }
    assert_equal 1, kinds.count { |n| n.include?(I18n.t("ui.facturable_hors_forfait")) }
  end

  # --- #112 : toggle « activer le suivi du temps » par projet -----------------

  test "an admin toggles time tracking on the project settings" do
    @project.update!(time_tracking_enabled: false)
    patch project_path(@project), params: { project: { time_tracking_enabled: "1" } }
    assert @project.reload.time_tracking_enabled?
  end

  test "a non-admin cannot enable time tracking" do
    @project.update!(time_tracking_enabled: false)
    member = users(:two) # member of wallonie, not admin
    @project.project_memberships.create!(user: member)
    sign_in_as member
    post switch_hub_path(@hub)

    patch project_path(@project), params: { project: { time_tracking_enabled: "1" } }
    assert_not @project.reload.time_tracking_enabled?, "a non-admin must not flip the toggle"
  end

  test "with tracking disabled, logging time is refused and the form is hidden" do
    @project.update!(time_tracking_enabled: false)

    assert_no_difference -> { Timesheet.count } do
      post project_timesheets_path(@project), params: { timesheet: { worked_on: Date.current.to_s, hours: "2", billable: "1" } }
    end
    assert_redirected_to project_reporting_path(@project)
    assert_equal I18n.t("flash.timesheets.disabled"), flash[:alert]

    get project_reporting_path(@project, ancienne: 1)
    assert_select "[data-testid=timesheet-entry-form]", 0
    assert_select "[data-testid=timesheet-disabled-note]"
  end

  test "with tracking enabled, the entry form is shown" do
    get project_reporting_path(@project, ancienne: 1)
    assert_select "[data-testid=timesheet-entry-form]"
  end

  test "My Timesheets excludes entries from projects where tracking was turned off" do
    # Log time while enabled, then turn tracking off.
    post project_timesheets_path(@project), params: { timesheet: { worked_on: Date.current.to_s, hours: "4", description: "Défrichage", billable: "1" } }
    @project.update!(time_tracking_enabled: false)

    get my_timesheets_path(ancienne: 1)
    assert_response :success
    # The logged entry (its description) no longer appears — it was excluded. The
    # project name itself can still show in navigation, so we assert on the entry.
    assert_no_match(/Défrichage/, response.body)
  end
end
