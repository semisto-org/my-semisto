require "application_system_test_case"

# #749 — le parcours RÉEL demandé par la DoD : saisir un timesheet avec des
# kilomètres, déclencher le job, ouvrir la note générée et sa dépense, marquer
# payée. C'est de la comptabilité — le tour complet mérite d'être vu.
class TimesheetKilometersTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @hub.update!(timezone: "Europe/Brussels")
    @hub.ensure_default_structure!
    Membership.find_by(user: @user, hub: @hub)&.update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle",
                              creator: @user, time_tracking_enabled: true)
    @project.project_memberships.find_or_create_by!(user: @user)
    sign_in_as @user
  end

  test "saisir des km, générer la note, la payer — le tour complet" do
    # 1. La saisie, sur le timesheet lui-même.
    visit project_reporting_path(@project, ancienne: 1)
    assert_selector "[data-testid=timesheet-kilometers]"
    js_fill "timesheet[hours]", "3"
    js_fill "timesheet[kilometers]", "120"
    page.execute_script(<<~JS, 1.month.ago.to_date.to_s)
      const d = document.querySelector("input[name='timesheet[worked_on]']")
      d.value = arguments[0]; d.dispatchEvent(new Event('input', {bubbles: true}))
    JS
    js_submit "[data-testid=timesheet-entry-form] input[type=submit]"
    assert_eventually(120) { Timesheet.order(:id).last&.kilometers }
    screenshot_fullpage("749-saisie-km")

    # 2. Le job du 1er du mois.
    MileageClaimsGenerationJob.perform_now
    note = MileageClaim.find_by(hub: @hub, user: @user)
    assert_not_nil note
    assert_predicate note, :approved?

    # 3. La note générée, lisible avec son trajet.
    # (La page v1 de la note mène au tiroir de l'écran React.)
    visit "/app/administration/mileage?record=#{note.id}"
    assert_text note.reference
    assert_text "120"
    screenshot_fullpage("749-note-generee")

    # 4. La dépense, « prête au paiement » dans Administratio.
    assert_equal "ready_for_payment", note.expense.status

    # 5. Le paiement met à jour la dépense LIÉE, sans doublon.
    before = Expense.count
    note.mark_paid!(on: Date.current)
    assert_equal before, Expense.count
    assert_equal "paid", note.expense.reload.status
  end

  test "l'écran des notes ne propose plus d'en introduire une" do
    visit "/app/administration/mileage"
    assert_no_text "Nouvelle note"
    assert_text I18n.t("administratio.mileage_claims.auto_notice")
    screenshot_fullpage("749-plus-de-saisie-manuelle")
  end
end
