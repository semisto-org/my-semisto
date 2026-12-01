require "test_helper"

# #747 — le ratio « facturé vs bénévole », sur les trois écrans qui le portent :
# « Mes heures » (avec sa plage de dates), Reporting → Timesheets, et le profil.
#
# Demande Michael du 2026-08-19 : chaque membre doit voir facilement sa part de
# temps facturée, et la tension bénévolat/facturable doit se voir sans chercher.
class TimesheetRatioTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user, time_tracking_enabled: true)
    @project.project_memberships.find_or_create_by!(user: @user)
  end

  def heure(hours:, billable:, worked_on: Date.current, rate_cents: nil, project: @project, user: @user,
            beyond_package: false)
    Recording.compose!(bucket: project, creator: user, parent: nil,
                       recordable: Timesheet.new(user: user, hours: hours, billable: billable,
                                                 beyond_package: beyond_package,
                                                 worked_on: worked_on, rate_cents: rate_cents),
                       title: "temps")
  end

  # ── « Mes heures » : la plage ──────────────────────────────────────────
  test "la plage borne la liste, le total ET le ratio" do
    heure(hours: 6, billable: true, worked_on: Date.current)
    heure(hours: 10, billable: false, worked_on: 2.years.ago.to_date)

    get my_timesheets_path(from: 1.month.ago.to_date, to: Date.current)
    assert_response :success
    assert_select "[data-testid=timesheet-row]", 1
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 100)
    assert_no_match(/10 h/, css_select("[data-testid=ratio-total]").sole.text)
  end

  test "l'URL porte la plage — l'écran est partageable et rechargeable" do
    heure(hours: 3, billable: true)
    get my_timesheets_path(preset: "month")
    assert_response :success
    assert_select "[data-testid=range-preset-month][aria-current=page]"
    # Les champs libres reflètent la plage résolue.
    assert_equal Date.current.beginning_of_month.to_s, css_select("[data-testid=range-from]").sole["value"]
    assert_equal Date.current.to_s, css_select("[data-testid=range-to]").sole["value"]
  end

  test "les quatre presets sont offerts, et « cette année » est le défaut" do
    get my_timesheets_path
    assert_response :success
    %w[month quarter year all].each { |k| assert_select "[data-testid=range-preset-#{k}]" }
    assert_select "[data-testid=range-preset-year][aria-current=page]"
  end

  test "une date invalide dans l'URL ne casse pas l'écran" do
    get my_timesheets_path(from: "pas-une-date", to: "42")
    assert_response :success
    assert_select "[data-testid=timesheet-ratio]"
  end

  # ── « Mes heures » : le bloc ──────────────────────────────────────────
  test "le bloc dit la part, les deux volumes et la valorisation" do
    heure(hours: 6, billable: true, rate_cents: 5_000)
    heure(hours: 2, billable: true)
    heure(hours: 2, billable: false)

    get my_timesheets_path(preset: "year")
    assert_response :success
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 80)
    assert_match "8 h", css_select("[data-testid=ratio-billable]").sole.text
    assert_match "2 h", css_select("[data-testid=ratio-volunteer]").sole.text
    # 6 h × 50 € = 300 €, et l'assiette est DITE parce qu'elle diffère du facturable.
    assert_match "300", css_select("[data-testid=ratio-value]").sole.text
    assert_match I18n.t("ui.ratio_valorisation_partielle", hours: "6 h"),
                 css_select("[data-testid=ratio-value-basis]").sole.text
  end

  # ── ISC-1239 (#1242) — le hors forfait a SA ligne ──────────────────────
  #
  # Le jeu de l'issue : 2 h dans le forfait, 1 h hors forfait, 1 h Semos.
  test "le bloc sort trois volumes, et le pourcentage ne change pas de sens" do
    heure(hours: 2, billable: true)
    heure(hours: 1, billable: true, beyond_package: true)
    heure(hours: 1, billable: false)

    get my_timesheets_path(preset: "year")
    assert_response :success

    assert_match "2 h", css_select("[data-testid=ratio-billable]").sole.text
    assert_match "1 h", css_select("[data-testid=ratio-beyond-package]").sole.text
    assert_match "1 h", css_select("[data-testid=ratio-volunteer]").sole.text
    # 3 h facturables sur 4 : le hors-forfait RESTE facturable, donc la part ne
    # bouge pas d'un pouce — c'est la définition qu'on garde (décision 2026-09-15).
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 75)
  end

  test "déclarer des heures hors forfait ne déplace pas la part facturée" do
    ligne = heure(hours: 4, billable: true).recordable
    get my_timesheets_path(preset: "year")
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 100)

    ligne.update!(beyond_package: true)
    get my_timesheets_path(preset: "year")
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 100)
    assert_match "0 h", css_select("[data-testid=ratio-billable]").sole.text
    assert_match "4 h", css_select("[data-testid=ratio-beyond-package]").sole.text
  end

  test "sans aucun taux, la ligne € ne se rend pas" do
    heure(hours: 4, billable: true)
    get my_timesheets_path
    assert_select "[data-testid=ratio-value]", 0
  end

  test "une période vide le DIT, plutôt que d'afficher 0 %" do
    get my_timesheets_path(from: 3.years.ago.to_date, to: 2.years.ago.to_date)
    assert_response :success
    assert_select "[data-testid=ratio-empty]", text: I18n.t("ui.ratio_aucune_heure")
    assert_select "[data-testid=ratio-share]", 0
  end

  test "100 % facturé et 100 % bénévole s'affichent sans casser" do
    heure(hours: 4, billable: true)
    get my_timesheets_path
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 100)

    Recording.where(recordable_type: "Timesheet").find_each(&:destroy)
    heure(hours: 4, billable: false)
    get my_timesheets_path
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 0)
  end

  # ── #112 ───────────────────────────────────────────────────────────────
  test "un projet au suivi du temps désactivé n'entre ni dans la liste ni dans le ratio" do
    heure(hours: 5, billable: true)
    coupe = Project.create!(hub: @hub, name: "Sans suivi", kind: "circle", creator: @user, time_tracking_enabled: false)
    coupe.project_memberships.find_or_create_by!(user: @user)
    heure(hours: 99, billable: false, project: coupe)

    get my_timesheets_path
    assert_select "[data-testid=timesheet-row]", 1
    assert_match "5 h", css_select("[data-testid=ratio-total]").sole.text
    # Portée aux LIGNES : « 99 » se retrouve dans une empreinte d'asset de la
    # page, ce qui rendrait l'assertion vraie par accident.
    lignes = css_select("[data-testid=timesheet-row]").map(&:text).join(" ")
    assert_no_match(/99/, lignes)
    assert_no_match(/Sans suivi/, lignes)
  end

  # ── Le CSV ─────────────────────────────────────────────────────────────
  test "l'export CSV respecte la plage choisie" do
    heure(hours: 6, billable: true, worked_on: Date.current)
    heure(hours: 10, billable: false, worked_on: 2.years.ago.to_date)

    get my_timesheets_path(format: :csv, from: 1.month.ago.to_date, to: Date.current)
    assert_response :success
    lignes = response.body.lines
    assert_equal 2, lignes.size, "l'en-tête + la seule entrée de la plage"
    assert_match "6.0", lignes.last
    assert_no_match(/10\.0/, response.body,
      "un export qui ignore le filtre à l'écran est un piège")
  end

  test "le lien d'export porte la plage courante" do
    heure(hours: 3, billable: true)
    get my_timesheets_path(preset: "month")
    href = css_select("[data-testid=timesheets-csv]").sole["href"]
    assert_match "from=#{Date.current.beginning_of_month}", href
    assert_match "to=#{Date.current}", href
  end

  # ── Reporting ──────────────────────────────────────────────────────────
  test "Reporting → Timesheets rend le MÊME bloc, sur ses filtres" do
    heure(hours: 6, billable: true, rate_cents: 4_000)
    heure(hours: 6, billable: false)

    get timesheets_report_path(from: 1.month.ago.to_date, to: Date.current, person_id: @user.id)
    assert_response :success
    assert_select "[data-testid=timesheet-ratio]"
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 50)
    assert_match "240", css_select("[data-testid=ratio-value]").sole.text
  end

  test "Reporting : la plage du rapport change le bloc" do
    heure(hours: 6, billable: true, worked_on: 2.years.ago.to_date)
    get timesheets_report_path(from: 1.month.ago.to_date, to: Date.current)
    assert_select "[data-testid=ratio-empty]"
  end

  # ── Le profil ──────────────────────────────────────────────────────────
  test "le profil porte le bloc EN PERMANENCE, sur l'année en cours" do
    heure(hours: 6, billable: true, worked_on: Date.current)
    heure(hours: 2, billable: false, worked_on: Date.current)
    # Hors de l'année en cours : ne doit pas compter.
    heure(hours: 50, billable: false, worked_on: Date.current.beginning_of_year - 1.day)

    get account_path
    assert_response :success
    assert_select "[data-testid=account-timesheet-ratio]"
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 75)
    # Et le chemin pour changer la plage.
    assert_select "[data-testid=ratio-note] a[href=?]", my_timesheets_path
  end

  test "le profil rend le bloc même sans aucune heure — c'est une réponse" do
    get account_path
    assert_response :success
    assert_select "[data-testid=account-timesheet-ratio]"
    assert_select "[data-testid=ratio-empty]"
  end
end
