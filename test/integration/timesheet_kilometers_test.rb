require "test_helper"

# #749 — les kilomètres se saisissent sur le TIMESHEET, et la note de frais
# manuelle disparaît (décision Michael du 2026-08-19, « timesheet seulement »).
class TimesheetKilometersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_by(user: @user, hub: @hub)&.update!(role: "admin")
    # Administratio est une lentille GRANT-GATED : être admin du hub ne suffit pas.
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)
    @projet = Project.create!(hub: @hub, name: "Chantier", kind: "circle",
                              creator: @user, time_tracking_enabled: true)
    @projet.project_memberships.find_or_create_by!(user: @user)
  end

  # ── La saisie ──────────────────────────────────────────────────────────
  test "le formulaire porte le champ kilomètres, et la saisie le persiste" do
    get project_reporting_path(@projet, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=timesheet-kilometers]"

    post project_timesheets_path(@projet), params: {
      timesheet: { worked_on: Date.current, hours: 3, description: "Chantier", kilometers: 42 }
    }
    assert_equal 42, Timesheet.order(:id).last.kilometers
  end

  test "sans kilomètres saisis, la ligne vaut zéro — pas nil" do
    post project_timesheets_path(@projet), params: {
      timesheet: { worked_on: Date.current, hours: 3, description: "Sans trajet" }
    }
    assert_equal 0, Timesheet.order(:id).last.kilometers
  end

  test "des kilomètres négatifs sont refusés au modèle" do
    ligne = Timesheet.new(user: @user, hours: 1, worked_on: Date.current, kilometers: -5)
    assert_not ligne.valid?
    assert_includes ligne.errors.attribute_names, :kilometers
  end

  # ── L'affichage ────────────────────────────────────────────────────────
  test "« Mes heures » affiche les kilomètres, et se tait quand il n'y en a pas" do
    ligne(km: 42)
    ligne(km: 0)
    get my_timesheets_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=timesheet-km]", 1
    assert_match "42 km", response.body
  end

  test "le CSV porte une colonne Kilometres" do
    ligne(km: 42)
    get my_timesheets_path(format: :csv)
    assert_response :success
    assert_match "Kilometres", response.body.lines.first
    assert_match "42", response.body.lines.last
  end

  # ── La fermeture de la saisie manuelle ─────────────────────────────────
  test "les routes new/create de note de frais n'existent plus" do
    # Le helper d'URL n'existe plus DU TOUT — la route est retirée, pas seulement
    # inaccessible. C'est la preuve la plus forte qu'on puisse en donner.
    assert_raises(NoMethodError) do
      Rails.application.routes.url_helpers.new_administratio_mileage_claim_path
    end
    # `/mileage_claims/new` tombe désormais sur `show` avec l'id « new » : la
    # ressource n'existe pas, donc 404. Pas de formulaire, pas de création.
    get "/administratio/mileage_claims/new"
    assert_response :not_found
  end

  test "l'écran des notes ne propose plus d'en introduire une, et dit pourquoi" do
    # L'écran est React : la page v1 y mène, et l'API porte l'avis (affiché en tête de la liste).
    get administratio_mileage_claims_path
    assert_response :redirect
    assert_match %r{\A(http://www\.example\.com)?/app/administratif/frais-km}, response.location
    get "/api/v1/my/administratif/frais-km"
    assert_response :success
    assert_equal I18n.t("administratio.mileage_claims.auto_notice"), response.parsed_body.dig("administratif_frais_km", "avis")
  end

  test "une note SOUMISE avant la bascule reste décidable et payable" do
    @hub.ensure_default_structure!
    note = @hub.mileage_claims.create!(user: @user, structure: @hub.ensure_default_structure!,
                                       kilometers: 30, period: "2026-06", status: "submitted")
    post approve_administratio_mileage_claim_path(note)
    assert_predicate note.reload, :approved?

    # Elle n'a PAS de dépense pré-générée : le paiement en crée une, comme avant.
    assert_nil note.expense
    assert_difference -> { Expense.count }, 1 do
      post pay_administratio_mileage_claim_path(note), params: { paid_on: Date.current }
    end
    assert_predicate note.reload, :paid?
    assert_equal "paid", note.expense.status
  end

  def ligne(km:, worked_on: Date.current)
    Recording.compose!(bucket: @projet, creator: @user, parent: nil,
                       recordable: Timesheet.new(user: @user, hours: 2, billable: true,
                                                 worked_on: worked_on, kilometers: km),
                       title: "temps").recordable
  end
end
