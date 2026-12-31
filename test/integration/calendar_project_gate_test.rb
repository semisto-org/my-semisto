require "test_helper"

# Le calendrier global ne parle que des projets dont l'outil Calendrier est
# ALLUMÉ (demande Michael, 2026-08-04, suite de la bascule #616) : la
# liste-filtre, le composer « Nouvel événement », et — par intersection — les
# sélections d'URL. Tous nourris par la même source (accessible_projects) :
# la porte est posée là, une fois.
class CalendarProjectGateTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @with_values = Project.create!(hub: @hub, name: "Avec agenda", kind: "circle",
                            access: "all_access", creator: @user)
    @with_values.install_tool!(kind: "schedule", creator: @user)

    @without = Project.create!(hub: @hub, name: "Sans agenda", kind: "circle",
                            access: "all_access", creator: @user)

    @off = Project.create!(hub: @hub, name: "Agenda eteint", kind: "circle",
                              access: "all_access", creator: @user)
    @off.install_tool!(kind: "schedule", creator: @user).update!(enabled: false)
  end

  test "la liste-filtre du calendrier ne montre que les projets au calendrier allumé" do
    get calendar_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=calendar-project-filter]", text: /Avec agenda/, count: 1
    assert_select "[data-testid=calendar-project-filter]", text: /Sans agenda/, count: 0
    assert_select "[data-testid=calendar-project-filter]", text: /Agenda eteint/, count: 0
  end

  test "le composer ne propose que ces projets en cible" do
    get new_calendar_event_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=target-project-select] option[value='#{@with_values.id}']", 1
    assert_select "[data-testid=target-project-select] option[value='#{@without.id}']", 0
    assert_select "[data-testid=target-project-select] option[value='#{@off.id}']", 0
  end

  # Les sélections d'URL s'intersectent avec la même source : un id forcé à la
  # main ne ressuscite ni le projet ni ses événements.
  test "un project_ids forcé dans l'URL ne fait pas rentrer un calendrier éteint" do
    Recording.compose!(bucket: @off, creator: @user,
                       parent: @off.tools.find_by(kind: "schedule").root_recording,
                       recordable: ScheduleEntry.new(starts_at: Date.current.noon, ends_at: Date.current.noon + 1.hour, all_day: false),
                       title: "Reunion fantome")

    get calendar_path(project_ids: [ @off.id ], ancienne: 1)
    assert_response :success
    assert_no_match(/Reunion fantome/, response.body)
  end

  # ── #1273 — LA BASCULE D'OUTIL PRIME SUR L'OUVERTURE AUX ARCHIVES ───────────
  #
  # Depuis ISC-1335, un projet ARCHIVÉ revient au calendrier global. La bascule
  # #616 n'en est pas emportée : les deux portes se composent, elles ne se
  # remplacent pas. Un projet rangé DONT le calendrier est éteint reste dehors —
  # c'est la combinaison que personne ne pense à essayer, et c'est celle qui
  # laisserait fuir un chantier qu'on avait explicitement retiré de l'écran.
  test "ISC-1342 un projet archivé au calendrier éteint reste hors de l'écran" do
    Recording.compose!(bucket: @off, creator: @user,
                       parent: @off.tools.find_by(kind: "schedule").root_recording,
                       recordable: ScheduleEntry.new(starts_at: Date.current.noon),
                       title: "Reunion rangee et eteinte")
    @off.archive!

    get calendar_path(ancienne: 1)
    assert_response :success
    assert_no_match(/Reunion rangee et eteinte/, response.body)
    assert_select "[data-testid=calendar-project-filter]", text: /Agenda eteint/, count: 0
  end

  # ISC-1340 — L'ÉCRAN S'ÉLARGIT, LA FRONTIÈRE D'ÉCRITURE NE BOUGE PAS D'UN IOTA.
  # On n'écrit pas dans un chantier rangé : le composer ne le propose pas, et un
  # POST forgé sur son identifiant ne crée RIEN — la preuve se lit sur le COMPTE
  # de `ScheduleEntry`, jamais sur le seul flash.
  test "ISC-1340 le composer ignore un projet archivé, et le POST forgé ne crée rien" do
    @with_values.archive!

    get new_calendar_event_path(ancienne: 1)
    assert_select "[data-testid=target-project-select] option[value='#{@with_values.id}']", 0

    assert_no_difference -> { ScheduleEntry.count } do
      post calendar_events_path, params: {
        target_project_id: @with_values.id,
        schedule_entry: { title: "Reunion dans un projet range",
                          starts_at: Date.current.noon.to_s, all_day: "0", recurrence: "none" }
      }
    end
    assert_redirected_to new_calendar_event_path
  end
end
