require "application_system_test_case"

# ISC-1039→1041 (#1161) — ANNULER un événement, AU NAVIGATEUR.
#
# Ce que seul le banc système peut prouver : la modale de confirmation s'ouvre
# vraiment (le <dialog> natif est piloté par Stimulus — un banc d'intégration ne
# voit que le HTML), le motif se saisit, et l'état se VOIT ensuite — bandeau sur
# la fiche, puce barrée avec sa pastille au calendrier. Et le retour : rétablir
# efface tout.
#
# Le fichier suit la note de flakiness de `schedule_modals_test` : les
# contrôleurs Stimulus se chargent en eager ASYNCHRONE, donc on attend la
# connexion réelle avant d'interagir.
class ScheduleCancellationTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10),
                                                                  ends_at: 3.days.from_now.change(hour: 12),
                                                                  location: "Les 4 Sources"),
                                    title: "Semisto Day — automne")
  end

  test "annuler un événement depuis sa fiche, avec un motif, puis le rétablir" do
    sign_in_as @user
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=event-title]", text: "Semisto Day — automne"

    # Le geste vit derrière le ··· : ouvrir le menu, puis la modale.
    wait_for_stimulus("overflow-menu")
    find("[data-testid=overflow-trigger]", match: :first).click
    find("[data-testid=event-cancel-open]").click
    assert_selector "[data-testid=event-cancel-modal][open]", wait: ATTENTE_SERVEUR

    fill_in "reason", with: "Reporté au 12 octobre"
    find("[data-testid=event-cancel-confirm]").click

    # LA FICHE : bandeau d'état, motif, titre barré, aucun geste de réunion.
    assert_selector "[data-testid=event-cancelled-banner]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=event-cancelled-reason]", text: "Reporté au 12 octobre"
    assert_no_selector "[data-testid=meeting-start]"
    screenshot_responsive("event-cancelled-fiche")

    # LE CALENDRIER (du hub, filtré sur le projet) : la puce reste, barrée, avec sa pastille.
    visit calendar_path(project_ids: [ @project.id ], view: "calendar",
                        month: @recording.recordable.starts_at.strftime("%Y-%m"))
    assert_selector "[data-testid=cal-event-cancelled]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=cal-event-title].line-through", text: "Semisto Day — automne"
    screenshot_responsive("event-cancelled-calendrier")

    # RÉTABLIR : tout revient.
    visit schedule_entry_path(@recording)
    wait_for_stimulus("overflow-menu")
    find("[data-testid=overflow-trigger]", match: :first).click
    accept_confirm { find("[data-testid=event-reinstate]").click }

    assert_no_selector "[data-testid=event-cancelled-banner]", wait: ATTENTE_SERVEUR
    assert_not @recording.recordable.reload.cancelled?
  end
end
