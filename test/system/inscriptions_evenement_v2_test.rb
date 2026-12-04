require "application_system_test_case"

# v2, les inscriptions publiques d'un événement dans un vrai navigateur : de la
# fiche v1 (« Pointer les présences ») à l'écran React, pointer une présence et
# une excuse (en base), désinscrire avec la confirmation en ligne, puis
# remercier les présent·es et excusé·es (les e-mails partent) ; et la page ne
# déborde ni à 1280, ni à 390, ni à 320 px, même avec une réponse d'un seul
# tenant. Personnes fictives.
class InscriptionsEvenementV2Test < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @projet = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    @event = Recording.compose!(bucket: @projet, creator: @moi, parent: agenda,
      recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9)), title: "Chantier participatif")
    @form = @event.recordable.create_registration_form!(enabled: true, phone_requirement: "optional",
      fields: [ { "id" => "f_repas01", "kind" => "short_text", "label" => "Allergies", "help" => "", "required" => false, "options" => [] } ])
    @alice = @form.registrations.create!(first_name: "Alice", last_name: "Exemple", email: "alice@exemple.org",
                                         answers: { "f_repas01" => "Aucuneallergieconnuejusquiciparmilesparticipantsduchantier" })
    @bruno = @form.registrations.create!(first_name: "Bruno", last_name: "Fictif", email: "bruno@exemple.org")
    @chloe = @form.registrations.create!(first_name: "Chloé", last_name: "Partie", email: "chloe@exemple.org")
  end

  def bascule_sur_le_hub!
    visit hubs_path
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  def ligne(nom) = find("[data-testid=check-in-row]", text: nom)

  test "de la fiche au pointage, désinscrire, puis remercier" do
    sign_in_as @moi
    bascule_sur_le_hub!
    visit schedule_entry_path(@event)
    lien = find("[data-testid=event-registrations-check-in]")
    assert_equal "/app/events/#{@event.id}/registrations?hub=#{@hub.id}", URI(lien[:href]).request_uri
    en_mobile(largeur: 390, hauteur: 800) do
      visit "/app/events/#{@event.id}/registrations?hub=#{@hub.id}"
      assert_selector "[data-testid=check-in-row]", count: 3, wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=event-registrations-public-link]", text: "/events/#{@form.token}/register"

      within(ligne("Alice Exemple")) { js_click("[data-testid=check-in-toggle]") }
      assert_selector "[data-testid=check-in-row][data-attendance=present]", text: "Alice Exemple", wait: ATTENTE_SERVEUR
      attendre_en_base!("la présence n'a pas été pointée") { @alice.reload.checked_in? }
      within(ligne("Bruno Fictif")) { js_click("[data-testid=check-in-excuse]") }
      assert_selector "[data-testid=check-in-row][data-attendance=excused]", text: "Bruno Fictif", wait: ATTENTE_SERVEUR
      attendre_en_base!("l'excuse n'a pas été posée") { @bruno.reload.excused? }

      within(ligne("Chloé Partie")) { js_click("[data-testid=event-registration-remove]") }
      within("[data-testid=event-registration-remove-confirm]") { js_click("button", text: "Désinscrire") }
      assert_selector "[data-testid=check-in-row]", count: 2, wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=event-registrations-notice]", text: "Chloé Partie est désinscrit·e."
      attendre_en_base!("la désinscription n'a pas été enregistrée") { @chloe.reload.cancelled? }

      js_click("[data-testid=thank-send]")
      within("[data-testid=thank-confirm]") { js_click("button", text: "Envoyer") }
      assert_selector "[data-testid=event-registrations-notice]", text: "Message de remerciement envoyé à 2 personnes.", wait: ATTENTE_SERVEUR
      perform_enqueued_jobs
      assert @alice.reload.thanked_at.present? && @bruno.reload.thanked_at.present?, "le remerciement n'est pas parti"
      screenshot_fullpage "inscriptions-evenement"
    end
  end

  test "la page ne déborde pas, à 1280, 390 et 320 px" do
    sign_in_as @moi
    bascule_sur_le_hub!
    verifier = lambda do |largeur|
      visit "/app/events/#{@event.id}/registrations?hub=#{@hub.id}"
      assert_selector "[data-testid=check-in-row]", count: 3, wait: ATTENTE_SERVEUR
      assert_not deborde?, "la page déborde à #{largeur} px"
    end
    page.current_window.resize_to(1280, 900)
    verifier.call(1280)
    [ 390, 320 ].each { |l| en_mobile(largeur: l, hauteur: 700) { verifier.call(l) } }
  end
end
