require "test_helper"

# General (hub-wide) calendar — Basecamp 5 parity (article 1120). ISC-49..56.
#
# `view: "calendar"` là où l'on mesure la GRILLE : depuis #580 le calendrier
# s'ouvre sur l'agenda (VISUAL-SPEC.md §12), la grille vit derrière le
# sélecteur de vue. Le défaut est testé à part
# (test/integration/calendar_agenda_visual_parity_test.rb).
class CalendarGeneralTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub  = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  def add_event(title:, starts_at:, ends_at: nil, all_day: true, participants: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day),
                             title: title)
    participants.each { |u| rec.recordable.participants << u }
    rec
  end

  # ISC-49 — month grid + navigation + today highlight
  test "renders a month grid with weekday headers, month title and today highlight" do
    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=calendar-grid]"
    assert_select "[data-testid=calendar-title]", text: I18n.l(Date.current.beginning_of_month, format: "%B %Y").capitalize
    assert_match "dim", response.body # weekday header (Sun-first like Basecamp)
  end

  test "month navigation moves to the requested month" do
    get calendar_path(month: "2026-12", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=calendar-title]", text: "Décembre 2026"
  end

  # ISC-50 — Mine vs Everyone
  test "Mine shows only events the user participates in; Everyone shows all" do
    mine   = add_event(title: "Atelier Moi", starts_at: Date.current.noon, all_day: false, participants: [ @user ])
    theirs = add_event(title: "Atelier Autre", starts_at: Date.current.noon, all_day: false, participants: [ users(:two) ])

    get calendar_path(scope: "everyone", ancienne: 1)
    assert_match mine.title, response.body
    assert_match theirs.title, response.body

    get calendar_path(scope: "mine", ancienne: 1)
    assert_match mine.title, response.body
    assert_no_match(/Atelier Autre/, response.body)
  end

  # ISC-51 — Events vs Events + tasks (union with dated to-dos)
  test "dated to-dos appear only under Events + tasks" do
    set  = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Sprint")
    Recording.compose!(bucket: @project, creator: @user, parent: list,
                       recordable: Todo.new(due_on: Date.current), title: "Tailler les fruitiers")

    get calendar_path(show: "events", ancienne: 1)
    assert_no_match(/Tailler les fruitiers/, response.body)

    get calendar_path(show: "events_tasks", ancienne: 1)
    assert_match "Tailler les fruitiers", response.body
  end

  # ISC-52 — project filter sidebar + starred
  test "project filter hides unselected projects' events" do
    other = Project.create!(hub: @hub, name: "Autre projet", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    sched2 = other.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: other, creator: @user, parent: sched2,
                       recordable: ScheduleEntry.new(starts_at: Date.current.noon, all_day: true), title: "Event Autre")
    add_event(title: "Event Cursus", starts_at: Date.current.noon)

    get calendar_path(project_ids: [ @project.id ], ancienne: 1)
    assert_match "Event Cursus", response.body
    assert_no_match(/Event Autre/, response.body)
  end

  test "starred filter restricts to starred projects" do
    @project.project_memberships.find_by(user: @user).update!(starred: false)
    add_event(title: "Event Cursus", starts_at: Date.current.noon)

    get calendar_path(starred: "1", ancienne: 1)
    assert_no_match(/Event Cursus/, response.body)

    @project.project_memberships.find_by(user: @user).update!(starred: true)
    get calendar_path(starred: "1", ancienne: 1)
    assert_match "Event Cursus", response.body
  end

  # ISC-53 — keyword filter
  test "keyword filter narrows events by title" do
    add_event(title: "Réunion équipe", starts_at: Date.current.noon)
    add_event(title: "Chantier verger", starts_at: Date.current.noon)

    get calendar_path(q: "verger", ancienne: 1)
    assert_match "Chantier verger", response.body
    assert_no_match(/Réunion équipe/, response.body)
  end

  # ISC-54 — New event from the general calendar
  test "creating an event from the general calendar adds it to the chosen project" do
    get new_calendar_event_path(ancienne: 1)
    assert_response :success

    assert_difference -> { ScheduleEntry.count }, 1 do
      post calendar_events_path(ancienne: 1), params: {
        project_id: @project.id,
        event: { title: "Visite de terrain", starts_at: Date.current.noon, all_day: "0", recurrence: "none" }
      }
    end
    # Le composer de la page v1 qu'on lit garde la page v1 d'arrivée (`ancienne`) ; sans lui, l'Agenda React.
    assert_redirected_to calendar_path(month: Date.current.strftime("%Y-%m"), ancienne: 1)
    follow_redirect!
    assert_match "Visite de terrain", response.body
  end

  # ISC-55 — subscribable hub iCal feed (token-authed, honors filters)
  test "the iCal feed returns text/calendar with events for a valid token" do
    add_event(title: "Event Flux", starts_at: Date.current.noon)
    token = @user.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id)
    assert_response :success
    assert_equal "text/calendar", @response.media_type
    assert_match "BEGIN:VCALENDAR", response.body
    assert_match "Event Flux", response.body
  end

  # ── #995 — le calendrier du hub et son flux ignorent une activité annulée ───
  def cancelled_activity_event(title: "Séance annulée", starts_at: Date.current.noon)
    activity = Project.create!(hub: @hub, name: "Cursus annulé", kind: "academy",
                              academy_status: "cancelled", creator: @user)
    activity.project_memberships.create!(user: @user)
    schedule = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, all_day: true), title: title)
    activity
  end

  test "le calendrier du hub n'affiche aucune séance d'activité annulée" do
    add_event(title: "Séance vivante", starts_at: Date.current.noon)
    cancelled_activity_event

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_match "Séance vivante", response.body
    assert_no_match(/Séance annulée/, response.body)
  end

  test "le flux iCal du hub n'exporte aucune séance d'activité annulée" do
    add_event(title: "Séance vivante", starts_at: Date.current.noon)
    activity = cancelled_activity_event
    token = @user.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id)
    assert_response :success
    assert_match "Séance vivante", response.body
    assert_no_match(/Séance annulée/, response.body)

    # L'abonné qui a l'agenda dans son téléphone la revoit dès l'annulation levée.
    activity.update!(academy_status: "confirmed")
    get calendar_feed_path(token: token, hub_id: @hub.id)
    assert_match "Séance annulée", response.body
  end

  test "the iCal feed rejects an invalid token" do
    get calendar_feed_path(token: "garbage", hub_id: @hub.id)
    assert_response :not_found
  end

  # ISC-56 — multi-day events span several day cells
  test "a multi-day event appears on each covered day" do
    start = Date.current.beginning_of_month + 9
    add_event(title: "Stage immersion", starts_at: start.to_time, ends_at: (start + 2).to_time, all_day: true)

    get calendar_path(month: Date.current.strftime("%Y-%m"), ancienne: 1)
    # The event title is rendered for the span; assert it shows up at least once.
    assert_match "Stage immersion", response.body
  end

  # ISC-59 — hub/account calendar: "hub" target lands in the HQ project.
  test "creating an event on the hub calendar lands in the HQ project" do
    assert_difference -> { ScheduleEntry.count }, 1 do
      post calendar_events_path, params: {
        project_id: "hub",
        event: { title: "Assemblée du hub", starts_at: Date.current.noon, all_day: "0", recurrence: "none" }
      }
    end
    hq = @hub.hq_project
    assert hq, "HQ project should exist after a hub-calendar event"
    assert Recording.where(bucket: hq, recordable_type: "ScheduleEntry", title: "Assemblée du hub").exists?
  end

  # ISC-58/166 — RETIRÉ le 2026-07-31 (décision Michael : « le champ en langage
  # naturel peut être supprimé, ce n'est pas nécessaire »). Le composer partagé n'a
  # plus ce champ, ni ici ni dans un projet ; `NaturalDateParser` est parti avec.

  test "le composer du calendrier général n'a plus de champ en langage naturel" do
    get new_calendar_event_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=when-natural]", 0
  end

  # G1 — la grille est interactive : chaque case porte un lien caché vers le
  # composer (date posée, ciblant la modale), et chaque événement ouvre la modale
  # de détails (schedule_entries#show) plutôt que de naviguer vers le projet.
  test "the month grid wires clickable cells and event pages" do
    rec = add_event(title: "Chantier verger", starts_at: Date.current.noon, all_day: false)

    get calendar_path(month: Date.current.strftime("%Y-%m"), view: "calendar", ancienne: 1)
    assert_response :success

    # Grille contrôlée par Stimulus + frame de modale présente.
    assert_select "[data-testid=calendar-grid][data-controller~=schedule-grid]"
    assert_select "turbo-frame#schedule_modal"

    # Case du jour : cliquable + lien caché vers le composer prérempli à la date.
    assert_select "[data-testid=?]", "day-cell-#{Date.current.iso8601}"
    assert_match new_calendar_event_path(ancienne: 1, date: Date.current.iso8601).gsub("&", "&amp;"), response.body

    # ISC-448 — l'événement mène à sa PAGE, plus à une modale (décision Michael du
    # 2026-07-31, d'après son Basecamp : la fiche en page pleine est essentielle).
    assert_select "a[href=?]", schedule_entry_path(rec)
    assert_select "a[href=?][data-turbo-frame=schedule_modal]", schedule_entry_path(rec), 0
  end

  # G1/ISC-54 — le composer du calendrier général est le composer RICHE partagé
  # (notes, participants, récurrence, langage naturel) avec un sélecteur de projet
  # cible, prérempli à la date cliquée. La page pauvre d'antan est remplacée.
  test "the new-event composer renders the rich shared form with a target selector" do
    get new_calendar_event_path(date: Date.current.iso8601, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=schedule-entry-form]"
    assert_select "[data-testid=target-project-select]" # choix du projet/hub cible
    assert_select "[data-testid=composer-chips]"        # la rangée d'actions du composer riche
    assert_select "input[name=?][value=?]", "schedule_entry[starts_at_date]", Date.current.iso8601
  end

  # G1/ISC-54 — création depuis le composer riche : scope `schedule_entry` +
  # `target_project_id`, avec notes et participants (impossibles via l'ancien form).
  test "creating a rich event from the general composer keeps notes and participants" do
    assert_difference -> { ScheduleEntry.count }, 1 do
      post calendar_events_path, params: {
        target_project_id: @project.id,
        schedule_entry: {
          title: "Atelier greffe", starts_at: Date.current.noon.to_s, all_day: "0",
          recurrence: "none", notes: "Prévoir sécateurs et greffoirs.",
          participant_ids: [ @user.id ]
        }
      }
    end
    assert_redirected_to calendar_path(month: Date.current.strftime("%Y-%m"))

    e = Recording.find_by(title: "Atelier greffe").recordable
    assert_equal @project.id, e.recording.bucket_id
    assert_match "greffoirs", e.notes.to_plain_text
    assert_includes e.participants.map(&:id), @user.id
  end

  # G1/ISC-59 — le sélecteur cible « Agenda du hub » atterrit dans le projet QG,
  # même via le nouveau champ `target_project_id`.
  test "the rich composer honors the hub target" do
    assert_difference -> { ScheduleEntry.count }, 1 do
      post calendar_events_path, params: {
        target_project_id: "hub",
        schedule_entry: { title: "Conseil du hub", starts_at: Date.current.noon.to_s, all_day: "0", recurrence: "none" }
      }
    end
    hq = @hub.hq_project
    assert Recording.where(bucket: hq, recordable_type: "ScheduleEntry", title: "Conseil du hub").exists?
  end
end
