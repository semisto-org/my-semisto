require "test_helper"

# 2026-10-26 — « Les midis Terranova », hebdomadaire le lundi dès le 2 novembre,
# créé depuis le calendrier du hub. Trois défauts, relevés par Michael :
#   · la grille ne montrait que la première date (les occurrences naissaient
#     dans un job, APRÈS la redirection qui affiche le mois) ;
#   · « Semaine prochaine » montrait le lundi 2 DEUX fois (la règle et sa
#     première occurrence, rendues l'une et l'autre) ;
#   · la série s'arrêtait six mois après sa création sur le calendrier du hub.
class CalendarRecurrenceHubTest < ActionDispatch::IntegrationTest
  TITLE = "Les midis Terranova"
  # Ce que le formulaire d'édition renvoie tel quel (les horaires et la règle).
  FORM = { title: TITLE, starts_at: "2026-11-02T12:00", ends_at: "2026-11-02T13:00",
                 recurrence: "weekly", meeting_mode: "0" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 26, 12, 30)
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def create_series
    post calendar_events_path(ancienne: 1), params: {
      target_project_id: "hub",
      schedule_entry: { title: TITLE, starts_at: "2026-11-02T12:00", ends_at: "2026-11-02T13:00",
                        recurrence: "weekly", meeting_mode: "0", participant_ids: [ @user.id ] }
    }
    assert_redirected_to calendar_path(month: "2026-11", ancienne: 1)
    ScheduleEntry.find_by!(recurrence_role: "series")
  end

  def title_bullets
    css_select("[data-testid=calendar-grid] [data-testid=cal-event]").select { |n| n["title"].to_s.include?(TITLE) }
  end

  def upcoming(group)
    css_select("[data-testid=upcoming-group-#{group}] li").map { |n| n.text.squish }.select { |t| t.include?(TITLE) }
  end

  test "la grille du mois montre chaque lundi dès la redirection, sans attendre le job" do
    create_series # le job reste en file : seule la création compte ici

    follow_redirect!
    assert_equal 5, title_bullets.size, "2, 9, 16, 23 et 30 novembre"
  end

  test "une seule entrée par lundi : la règle ne se rend pas à côté de ses occurrences" do
    series = perform_enqueued_jobs { create_series }
    assert series.series_instances.exists?(starts_at: series.starts_at), "la première occurrence existe bien"

    get calendar_path(view: "calendar", month: "2026-11", ancienne: 1)
    assert_equal 5, title_bullets.size
    assert_equal 1, upcoming(:next_week).size, "« Semaine prochaine » : le lundi 2 une seule fois"
    assert_match(/9 nov/, upcoming(:later).first, "« Plus tard » commence au lundi 9")
  end

  test "les occurrences gardent le choix « simple événement » de la série" do
    series = perform_enqueued_jobs { create_series }
    assert_not series.meeting_mode
    assert series.series_instances.any?
    assert series.series_instances.none?(&:meeting_mode)
  end

  test "la création et le job ne posent jamais deux fois la même occurrence" do
    series = perform_enqueued_jobs { create_series }
    ScheduleExpansionJob.perform_now(series.id)
    dates = series.series_instances.reload.map { |i| i.starts_at.to_date }
    assert_equal dates.uniq.size, dates.size
  end

  test "la passe de nuit fait glisser l'horizon : la série vit au-delà de six mois" do
    series = perform_enqueued_jobs { create_series }
    assert_not series.series_instances.exists?(starts_at: Time.zone.local(2027, 6, 7, 12)), "pas encore matérialisée"

    travel_to Time.zone.local(2027, 1, 4, 5, 40)
    ScheduleExpansionJob.perform_now
    assert series.series_instances.exists?(starts_at: Time.zone.local(2027, 6, 7, 12))

    get calendar_path(view: "calendar", month: "2027-06", ancienne: 1)
    assert_equal 5, title_bullets.size, "31 mai (en tête de grille), 7, 14, 21 et 28 juin"
  end

  # 2026-11-02 — le jour venu, le lundi 2 sortait encore DEUX fois ailleurs que
  # dans la grille : le panneau « Mes événements » de la My Bar, le bouton
  # « Rejoindre » (qui menait à la règle, pas à l'occurrence) et la frise des
  # rapports. Toutes passent par `Recording.without_series_rules`.
  test "le jour de la première occurrence, la règle ne double nulle part" do
    series = perform_enqueued_jobs { create_series }
    first = series.series_instances.find_by!(starts_at: series.starts_at).recording

    travel_to Time.zone.local(2026, 11, 2, 11, 50) do
      get my_events_tray_path
      assert_response :success
      assert_equal 1, css_select("[data-testid=tray-row]").count { |n| n.text.include?(TITLE) && n.text.include?("Auj.") },
                   "panneau « Mes événements » : le lundi 2 une seule fois"

      panes = CurrentEventsQuery.new(user: @user, hub: @hub).windows
      assert_equal [ first.id ], panes.select { |f| f.title == TITLE }.map(&:recording_id),
                   "le bouton « Rejoindre » mène à l'occurrence du jour"

      milestones = Reports::LineupQuery.new(user: @user, hub: @hub, from: Date.new(2026, 11, 1), to: Date.new(2026, 11, 3))
                                   .send(:dated_by_project).values.flatten.select { |m| m.title == TITLE }
      assert_equal 1, milestones.size, "frise des rapports : une seule fois"
    end
  end

  test "modifier toute la série refait les occurrences à venir, une par date" do
    series = perform_enqueued_jobs { create_series }
    rec_series = series.recording
    other = users(:two)

    patch schedule_entry_path(rec_series), params: {
      recurring_scope: "all",
      schedule_entry: FORM.merge(title: "#{TITLE} (Meet)", participant_ids: [ @user.id, other.id ])
    }
    assert_response :redirect

    active = series.series_instances.reload.select { |i| i.recording&.status == "active" }
    mondays = active.map { |i| i.starts_at.to_date }
    assert_includes mondays, Date.new(2026, 11, 9), "les occurrences à venir sont reposées"
    assert_equal mondays.uniq.size, mondays.size, "une seule occurrence active par lundi"
    assert active.all? { |i| i.participants.include?(other) }, "le nouvel invité suit dans chaque occurrence"
    assert active.all? { |i| i.recording.title == "#{TITLE} (Meet)" }
  end

  test "modifier la règle elle-même vaut pour toute la série, même sans portée" do
    series = perform_enqueued_jobs { create_series }
    other = users(:two)

    patch schedule_entry_path(series.recording), params: {
      schedule_entry: FORM.merge(participant_ids: [ @user.id, other.id ])
    }
    assert_response :redirect

    upcoming = series.series_instances.reload.select { |i| i.recording&.status == "active" && i.starts_at > Time.current }
    assert upcoming.any?
    assert upcoming.all? { |i| i.participants.include?(other) }, "l'invité ajouté sur la règle suit dans les occurrences"
  end

  test "l'API dit qui est la règle et qui est l'occurrence" do
    series = perform_enqueued_jobs { create_series }
    first = series.series_instances.find_by!(starts_at: series.starts_at)

    event = ->(rec) { JSON.parse(RecordingResource.new(rec).serialize).dig("recording", "event") }
    rule = event.(series.recording)
    occ = event.(first.recording)
    assert_equal %w[series weekly], rule.values_at("recurrence_role", "recurrence")
    assert_equal "instance", occ["recurrence_role"]
    assert_equal series.recording.id, occ["series_id"]
  end

  test "le flux iCal émet la règle avec sa RRULE, jamais ses occurrences" do
    series = perform_enqueued_jobs { create_series }
    token = @user.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id)
    assert_response :success
    assert_equal 1, response.body.scan("SUMMARY:#{TITLE}").size
    assert_includes response.body, "RRULE:FREQ=WEEKLY"

    # Et elle y reste quand sa date de départ sort de la fenêtre du flux.
    travel_to Time.zone.local(2027, 3, 1, 9)
    get calendar_feed_path(token: token, hub_id: @hub.id)
    assert_equal 1, response.body.scan("SUMMARY:#{TITLE}").size
    assert series.reload.series?
  end
end
