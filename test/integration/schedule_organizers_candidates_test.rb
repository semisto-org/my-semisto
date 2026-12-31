require "test_helper"

# #876 — QUI peut-on désigner ?
#
# Michael, 2026-08-24 : sur un événement du « Calendrier Semisto », le dropdown
# ne proposait que NOVA comme organisatrice. Le décor de test reproduit le cas
# RÉEL, sans quoi il ne prouverait rien : un hub avec plusieurs humains ET Nova,
# et un projet SANS aucun membre humain qui porte l'événement.
class ScheduleOrganizersCandidatesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @me = users(:one)
    @coequipiere = users(:two)
    @me.update!(full_name: "Michael Brasseur")
    @coequipiere.update!(full_name: "Maïlys Vanloo")
    @nova = User.nova
    Membership.find_or_create_by!(user: @nova, hub: @hub) { |m| m.role = "member" }

    sign_in_as @me
    post switch_hub_path(@hub)

    # LE cas de Michael : un calendrier de hub, dans un projet sans membre humain.
    @hub_calendar = Project.create!(hub: @hub, name: "Calendrier Semisto",
                                      kind: "circle", creator: @me, access: "all_access")
    @hub_calendar.project_memberships.destroy_all
    @hub_calendar.project_memberships.create!(user: @nova)
    @schedule = @hub_calendar.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
  end

  test "un projet sans membre humain propose quand même les humains du hub" do
    candidates = @hub_calendar.people_candidates
    assert_includes candidates, @me, "Michael doit pouvoir s'ajouter lui-même"
    assert_includes candidates, @coequipiere
    assert_not_empty candidates, "la liste n'est JAMAIS vide pour qui peut éditer"
  end

  test "Nova n'est jamais proposée — ni organisatrice, ni participante" do
    assert_not_includes @hub_calendar.people_candidates, @nova

    # Et même dans un projet où elle est membre AUX CÔTÉS d'humains.
    project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @me)
    project.project_memberships.find_or_create_by!(user: @me)
    project.project_memberships.find_or_create_by!(user: @nova)
    assert_includes project.members, @nova, "elle EST bien membre — on change ce qu'on propose, pas qui est membre"
    assert_includes project.people_candidates, @me
    assert_not_includes project.people_candidates, @nova
  end

  test "l'écran d'un événement de calendrier de hub propose Michael" do
    get new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=organizers-field]", 1
    assert_match @me.display_name, response.body
    assert_no_match(/data-name="Nova"/, response.body, "Nova n'entre pas dans le catalogue de candidats")
  end

  test "un projet à membres humains garde SES membres, pas tout le hub" do
    private = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            creator: @me, access: "invite_only")
    private.project_memberships.destroy_all
    private.project_memberships.find_or_create_by!(user: @me)
    private.project_memberships.find_or_create_by!(user: @nova)

    candidates = private.people_candidates
    assert_equal [ @me ], candidates, "un projet privé ne s'ouvre pas au hub entier"
  end

  test "l'isolation tient : un id d'un autre hub est REFUSÉ côté serveur" do
    foreign = User.create!(email_address: "cat-876@terranova.test", full_name: "Carla Catalunya",
                            kind: "human", password: "password")
    Membership.find_or_create_by!(user: foreign, hub: @other_hub) { |m| m.role = "member" }
    assert_not_includes @hub_calendar.people_candidates, foreign

    post schedule_schedule_entries_path(@schedule),
         params: { schedule_entry: { title: "Atelier", starts_at: "2026-09-01T10:00",
                                     organizer_ids: [ foreign.id ] } }
    entry = ScheduleEntry.order(:created_at).last
    assert_not_includes entry.organizers.to_a, foreign,
                        "un id forgé d'un autre hub ne doit pas devenir organisateur"
  end

  test "Nova posée par un POST forgé ne devient pas organisatrice" do
    post schedule_schedule_entries_path(@schedule),
         params: { schedule_entry: { title: "Atelier", starts_at: "2026-09-01T10:00",
                                     organizer_ids: [ @nova.id ] } }
    entry = ScheduleEntry.order(:created_at).last
    assert_not_includes entry.organizers.to_a, @nova
  end
end
