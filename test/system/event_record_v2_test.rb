require "application_system_test_case"

# v2, la fiche d'un événement en React (`/app/events/:id`), où mènent l'Agenda,
# l'Accueil et « Tout » par la porte `/open/recording/:id` : le titre, les
# inscriptions publiques (les ouvrir mène au pointage), la page de l'événement
# (la créer ouvre son éditeur). Ni débordement à 1280, 390 ou 320 px.
# Personnes fictives.
class EventRecordV2Test < ApplicationSystemTestCase
  setup do
    @me = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Chantiers de la forêt comestible", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    @event = Recording.compose!(bucket: @project, creator: @me, parent: agenda, title: "Chantier participatif",
                                recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9), location: "Le verger"))
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "la porte mène à la fiche React ; ouvrir les inscriptions, puis créer la page" do
    sign_in_as @me
    visit "/open/recording/#{@event.id}"
    assert_current_path "/app/events/#{@event.id}", wait: SERVER_WAIT
    assert_selector "h1", text: "Chantier participatif", wait: SERVER_WAIT
    assert_no_selector "[data-testid=event-ics]"
    assert_no_selector "a", text: "Ajouter à mon agenda (.ics)"

    js_click("[data-testid=event-registrations-open]")
    assert_current_path %r{/app/events/#{@event.id}/registrations}, wait: SERVER_WAIT
    wait_for_database!("le formulaire n'a pas été ouvert") { @event.recordable.reload.registration_form.present? }

    visit "/app/events/#{@event.id}"
    assert_selector "[data-testid=event-registrations]", text: "Inscriptions ouvertes", wait: SERVER_WAIT
    js_click("[data-testid=event-page-create]")
    assert_current_path %r{/app/projects/#{@project.id}/documents/document/\d+/edit}, wait: SERVER_WAIT
    assert @event.recordable.reload.page?, "la page de l'événement existe"
  end

  test "annuler l'événement avec un motif, puis le rétablir" do
    sign_in_as @me
    visit "/open/recording/#{@event.id}"
    assert_selector "h1", text: "Chantier participatif", wait: SERVER_WAIT
    js_click("[data-testid=event-cancel-open]")
    find("[data-testid=event-cancel-reason]").click
    find("[data-testid=event-cancel-reason]").fill_in(with: "Météo")
    js_click("[data-testid=event-cancel-confirm]")
    assert_selector "[data-testid=meeting-cancelled]", text: "Cette réunion est annulée.", wait: SERVER_WAIT
    wait_for_database!("l'événement n'a pas été annulé") { @event.recordable.reload.cancelled? }
    assert_equal "Météo", @event.recordable.cancellation_reason

    js_click("[data-testid=event-reinstate]")
    within("[data-testid=event-reinstate-confirm]") { click_button "Rétablir l'événement" }
    assert_no_selector "[data-testid=meeting-cancelled]", wait: SERVER_WAIT
    wait_for_database!("l'événement n'a pas été rétabli") { !@event.recordable.reload.cancelled? }
  end

  test "la fiche ne déborde pas, à 1280, 390 et 320 px" do
    @event.recordable.create_registration_form!(enabled: true)
    sign_in_as @me
    visit "/open/recording/#{@event.id}"
    assert_selector "h1", text: "Chantier participatif", wait: SERVER_WAIT
    page.current_window.resize_to(1280, 900)
    assert_not overflows?, "la fiche déborde à 1280 px"
    [ 390, 320 ].each do |width|
      on_mobile(largeur: width, hauteur: 700) do
        visit "/app/events/#{@event.id}"
        assert_selector "[data-testid=event-registrations]", wait: SERVER_WAIT
        assert_not overflows?, "la fiche déborde à #{width} px"
      end
    end
  end
end
