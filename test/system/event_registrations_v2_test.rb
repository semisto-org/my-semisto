require "application_system_test_case"

# v2, les inscriptions publiques d'un événement dans un vrai navigateur : de la
# fiche v1 (« Pointer les présences ») à l'écran React, pointer une présence et
# une excuse (en base), désinscrire avec la confirmation en ligne, puis
# remercier les présent·es et excusé·es (les e-mails partent) ; et la page ne
# déborde ni à 1280, ni à 390, ni à 320 px, même avec une réponse d'un seul
# tenant. Personnes fictives.
class EventRegistrationsV2Test < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @project = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    @event = Recording.compose!(bucket: @project, creator: @me, parent: agenda,
      recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9)), title: "Chantier participatif")
    @form = @event.recordable.create_registration_form!(enabled: true, phone_requirement: "optional",
      fields: [ { "id" => "f_repas01", "kind" => "short_text", "label" => "Allergies", "help" => "", "required" => false, "options" => [] } ])
    @alice = @form.registrations.create!(first_name: "Alice", last_name: "Exemple", email: "alice@exemple.org",
                                         answers: { "f_repas01" => "Aucuneallergieconnuejusquiciparmilesparticipantsduchantier" })
    @bruno = @form.registrations.create!(first_name: "Bruno", last_name: "Fictif", email: "bruno@exemple.org")
    @chloe = @form.registrations.create!(first_name: "Chloé", last_name: "Partie", email: "chloe@exemple.org")
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  def row(name) = find("[data-testid=check-in-row]", text: name)

  test "du pointage : désinscrire, puis remercier" do
    sign_in_as @me
    switched_to_hub!
    on_mobile(largeur: 390, hauteur: 800) do
      visit "/app/events/#{@event.id}/registrations?hub=#{@hub.id}"
      assert_selector "[data-testid=check-in-row]", count: 3, wait: SERVER_WAIT
      assert_selector "[data-testid=event-registrations-public-link]", text: "/events/#{@form.token}/register"

      within(row("Alice Exemple")) { js_click("[data-testid=check-in-toggle]") }
      assert_selector "[data-testid=check-in-row][data-attendance=present]", text: "Alice Exemple", wait: SERVER_WAIT
      wait_for_database!("la présence n'a pas été pointée") { @alice.reload.checked_in? }
      within(row("Bruno Fictif")) { js_click("[data-testid=check-in-excuse]") }
      assert_selector "[data-testid=check-in-row][data-attendance=excused]", text: "Bruno Fictif", wait: SERVER_WAIT
      wait_for_database!("l'excuse n'a pas été posée") { @bruno.reload.excused? }

      within(row("Chloé Partie")) { js_click("[data-testid=event-registration-remove]") }
      within("[data-testid=event-registration-remove-confirm]") { js_click("button", text: "Désinscrire") }
      assert_selector "[data-testid=check-in-row]", count: 2, wait: SERVER_WAIT
      assert_selector "[data-testid=event-registrations-notice]", text: "Chloé Partie est désinscrit·e."
      wait_for_database!("la désinscription n'a pas été enregistrée") { @chloe.reload.cancelled? }

      js_click("[data-testid=thank-send]")
      within("[data-testid=thank-confirm]") { js_click("button", text: "Envoyer") }
      assert_selector "[data-testid=event-registrations-notice]", text: "Message de remerciement envoyé à 2 personnes.", wait: SERVER_WAIT
      perform_enqueued_jobs
      assert @alice.reload.thanked_at.present? && @bruno.reload.thanked_at.present?, "le remerciement n'est pas parti"
      screenshot_fullpage "inscriptions-evenement"
    end
  end

  test "la page ne déborde pas, à 1280, 390 et 320 px" do
    sign_in_as @me
    switched_to_hub!
    check = lambda do |width|
      visit "/app/events/#{@event.id}/registrations?hub=#{@hub.id}"
      assert_selector "[data-testid=check-in-row]", count: 3, wait: SERVER_WAIT
      assert_not overflows?, "la page déborde à #{width} px"
    end
    page.current_window.resize_to(1280, 900)
    check.call(1280)
    [ 390, 320 ].each { |l| on_mobile(largeur: l, hauteur: 700) { check.call(l) } }
  end
end
