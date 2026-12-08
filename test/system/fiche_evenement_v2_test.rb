require "application_system_test_case"

# v2, la fiche d'un événement en React (`/app/events/:id`), où mènent l'Agenda,
# l'Accueil et « Tout » par la porte `/ouvrir/recording/:id` : le titre, le
# .ics, les inscriptions publiques (les ouvrir mène au pointage), la page de
# l'événement (la créer ouvre son éditeur). Ni débordement à 1280, 390 ou
# 320 px. Personnes fictives.
class FicheEvenementV2Test < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Chantiers de la forêt comestible", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    @event = Recording.compose!(bucket: @projet, creator: @moi, parent: agenda, title: "Chantier participatif",
                                recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9), location: "Le verger"))
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "la porte mène à la fiche React ; ouvrir les inscriptions, puis créer la page" do
    sign_in_as @moi
    visit "/ouvrir/recording/#{@event.id}"
    assert_current_path "/app/events/#{@event.id}", wait: ATTENTE_SERVEUR
    assert_selector "h1", text: "Chantier participatif", wait: ATTENTE_SERVEUR
    assert_selector "a[href='/schedule_entries/#{@event.id}/ical']", text: "Ajouter à mon agenda (.ics)"

    js_click("[data-testid=event-registrations-open]")
    assert_current_path %r{/app/events/#{@event.id}/registrations}, wait: ATTENTE_SERVEUR
    attendre_en_base!("le formulaire n'a pas été ouvert") { @event.recordable.reload.registration_form.present? }

    visit "/app/events/#{@event.id}"
    assert_selector "[data-testid=event-registrations]", text: "Inscriptions ouvertes", wait: ATTENTE_SERVEUR
    js_click("[data-testid=event-page-create]")
    assert_current_path %r{/app/projets/#{@projet.id}/documents/document/\d+/modifier}, wait: ATTENTE_SERVEUR
    assert @event.recordable.reload.page?, "la page de l'événement existe"
  end

  test "annuler l'événement avec un motif, puis le rétablir" do
    sign_in_as @moi
    visit "/ouvrir/recording/#{@event.id}"
    assert_selector "h1", text: "Chantier participatif", wait: ATTENTE_SERVEUR
    js_click("[data-testid=event-cancel-open]")
    find("[data-testid=event-cancel-reason]").click
    find("[data-testid=event-cancel-reason]").fill_in(with: "Météo")
    js_click("[data-testid=event-cancel-confirm]")
    assert_selector "[data-testid=meeting-cancelled]", text: "Cette réunion est annulée.", wait: ATTENTE_SERVEUR
    attendre_en_base!("l'événement n'a pas été annulé") { @event.recordable.reload.cancelled? }
    assert_equal "Météo", @event.recordable.cancellation_reason

    js_click("[data-testid=event-reinstate]")
    within("[data-testid=event-reinstate-confirm]") { click_button "Rétablir l'événement" }
    assert_no_selector "[data-testid=meeting-cancelled]", wait: ATTENTE_SERVEUR
    attendre_en_base!("l'événement n'a pas été rétabli") { !@event.recordable.reload.cancelled? }
  end

  test "la fiche ne déborde pas, à 1280, 390 et 320 px" do
    @event.recordable.create_registration_form!(enabled: true)
    sign_in_as @moi
    visit "/ouvrir/recording/#{@event.id}"
    assert_selector "h1", text: "Chantier participatif", wait: ATTENTE_SERVEUR
    page.current_window.resize_to(1280, 900)
    assert_not deborde?, "la fiche déborde à 1280 px"
    [ 390, 320 ].each do |largeur|
      en_mobile(largeur: largeur, hauteur: 700) do
        visit "/app/events/#{@event.id}"
        assert_selector "[data-testid=event-registrations]", wait: ATTENTE_SERVEUR
        assert_not deborde?, "la fiche déborde à #{largeur} px"
      end
    end
  end
end
