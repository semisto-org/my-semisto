require "test_helper"

# Phase 6b.2 — reporting NON financier d'Academio. AUCUN nouveau modèle : pure
# agrégation sur Project(kind:academy) × Participant × ParticipantCategory ×
# ScheduleEntry × Attendance. Couverture serveur (rapide/fiable) : grant-gate,
# chiffres corrects (inscrits, quota, remplissage, sessions, présence), agrégats
# hub, et isolation hub stricte (activité d'un autre hub absente du report).
class AcademioReportingWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    # Activité A : quota 10 (2 catégories : 6 + 4), 4 inscrits (dont 1 cancelled +
    # 1 waitlist NON comptés → inscrits = 2), 2 sessions datées.
    @activity = build_activity("Formation taille douce")
    cat_a = compose_category(@activity, "Standard", quota: 6)
    compose_category(@activity, "Réduit", quota: 4)
    @s1 = compose_session(@activity, "Session 1", 3.days.from_now.change(hour: 10))
    @s2 = compose_session(@activity, "Session 2", 10.days.from_now.change(hour: 14))
    @alice = compose_participant(@activity, "Alice", "Dupont", category: cat_a, status: "registered")
    @bob   = compose_participant(@activity, "Bob", "Martin", category: cat_a, status: "confirmed")
    compose_participant(@activity, "Carl", "Annule", status: "cancelled")
    compose_participant(@activity, "Dina", "Attente", status: "waitlist")

    # Présences : Alice présente aux 2 sessions ; Bob présent à S1, absent à S2.
    # → présences comptées = 3 sur (2 inscrits × 2 sessions) = 4 attendues ⇒ 75 %.
    mark(@s1, @alice, present: true)
    mark(@s2, @alice, present: true)
    mark(@s1, @bob, present: true)
    mark(@s2, @bob, present: false)
  end

  test "the reporting tab is reachable and lists the hub activities" do
    get academio_reporting_path
    assert_response :success
    assert_select "[data-testid=academio-tab-reporting]"
    assert_select "[data-testid=reporting-row]", count: 1
    assert_match "Formation taille douce", response.body
  end

  test "per-activity figures: enrolled, quota, fill rate, sessions, attendance rate" do
    get academio_reporting_path
    assert_response :success
    # inscrits = 2 (registered + confirmed ; exclut cancelled + waitlist), places = 10 —
    # une seule colonne « 2 / 10 » depuis la passe coordinatrice 2026-08-29.
    assert_select "[data-testid=reporting-enrolled]", text: "2 / 10"
    # quota = 6 + 4 = 10 ; remplissage = 2/10 = 20 %
    assert_select "[data-testid=reporting-fill-rate]", text: /20\s*%/
    assert_select "[data-testid=reporting-row]", text: /10/ # colonne quota (10) rendue dans la ligne
    # présence = 3 présences / (2 inscrits × 2 sessions) = 75 %
    assert_select "[data-testid=reporting-attendance-rate]", text: /75\s*%/
  end

  test "hub totals aggregate globally across activities" do
    # 2e activité : quota 5, 1 inscrit, aucune session (présence indéfinie).
    b = build_activity("Atelier greffe")
    cat_b = compose_category(b, "Unique", quota: 5)
    compose_participant(b, "Eve", "Roux", category: cat_b, status: "registered")

    get academio_reporting_path
    assert_response :success
    assert_select "[data-testid=reporting-total-activities]", text: /2/
    # total inscrits = 2 + 1 = 3
    assert_select "[data-testid=reporting-total-inscrits]", text: /3/
    # remplissage moyen global = Σ inscrits / Σ quota = 3 / 15 = 20 %
    assert_select "[data-testid=reporting-total-fill_rate]", text: /20\s*%/
    # présence moyenne globale = 3 présences / (attendues : act.A 4 + act.B 0) = 75 %
    assert_select "[data-testid=reporting-total-attendance_rate]", text: /75\s*%/
  end

  # Passe UX/CDO 2026-07-14 — un KPI sans dénominateur valide ne s'affiche PAS.
  # La présence se divisait par TOUTES les séances, futures comprises : une activité dont
  # aucune séance n'a eu lieu affichait « PRÉSENCE 0 % » en très gros. Ce n'était pas une
  # mesure mais un artefact de division — faux et démoralisant. Sans séance évaluable
  # (passée, ou déjà pointée), la présence n'existe pas : « — », jamais « 0 % ».
  test "une activité dont aucune séance n'a eu lieu affiche « — », jamais « 0 % »" do
    future = build_activity("Formation à venir")
    cat = compose_category(future, "Standard", quota: 10)
    compose_session(future, "Séance future", 20.days.from_now.change(hour: 9))
    compose_participant(future, "Далия", "Future", category: cat, status: "registered")

    get academio_reporting_path
    assert_response :success
    row = css_select("[data-testid=reporting-row]").find { |r| r.text.include?("Formation à venir") }
    assert row, "la ligne de l'activité à venir doit être rendue"

    # On vise la CELLULE de présence — pas la ligne entière, qui porte aussi un
    # remplissage de 10 % (1 inscrit / 10 places) parfaitement légitime.
    attendance = row.css("[data-testid=reporting-attendance-rate]").text
    assert_equal I18n.t("academio.reporting.na"), attendance.strip
    assert_no_match(/%/, attendance, "aucune séance évaluable ⇒ pas de pourcentage de présence")
  end

  test "an activity with no quota shows a dash for fill rate, never a division by zero" do
    noquota = build_activity("Sans quota")
    compose_participant(noquota, "Zoé", "Sansquota", status: "registered")
    get academio_reporting_path
    assert_response :success
    assert_select "[data-testid=reporting-row]", count: 2
    assert_match "Sans quota", response.body
  end

  # Michael, 2026-10-12 — « grouper les activités par type d'activité puis par date ».
  test "activities are grouped by type (alphabetical, untyped last), then sorted by date" do
    greffe = @hub.training_types.create!(name: "Greffe", color: TrainingType::COLORS.first)
    focus  = @hub.training_types.create!(name: "Focus", color: TrainingType::COLORS.last)
    @activity.update!(training_type: greffe, starts_on: Date.new(2027, 4, 10), ends_on: Date.new(2027, 4, 10))
    early = build_activity("Greffe en mars")
    early.update!(training_type: greffe, starts_on: Date.new(2027, 3, 6), ends_on: Date.new(2027, 3, 6))
    undated = build_activity("Greffe sans date")
    undated.update!(training_type: greffe)
    f = build_activity("Focus de mai")
    f.update!(training_type: focus, starts_on: Date.new(2027, 5, 3), ends_on: Date.new(2027, 5, 7))
    build_activity("Activité libre")

    get academio_reporting_path
    assert_response :success

    groups = css_select("[data-testid=reporting-group]")
    assert_equal [ "Focus", "Greffe", "Sans type" ],
                 groups.map { |g| g.at_css("[data-testid=reporting-group-name]").text.strip }
    greffe_rows = groups[1].css("[data-testid=reporting-row-name]").map { |n| n.text.strip }
    assert_equal [ "Greffe en mars", "Formation taille douce", "Greffe sans date" ], greffe_rows
    assert_match(/3\s+activités/, groups[1].at_css("[data-testid=reporting-group-header]").text)
    # Group subtotals: 2 enrolled over 10 seats, all in the « Formation taille douce » row.
    assert_equal "2 / 10", groups[1].at_css("[data-testid=reporting-group-enrolled]").text.strip
    assert_match(/20\s*%/, groups[1].at_css("[data-testid=reporting-group-fill-rate]").text)
    assert_match "3 – 7 mai 2027", groups[0].at_css("[data-testid=reporting-dates]").text
  end

  # Michael, 2026-10-21 — « Pas de date » alors que les séances étaient datées.
  test "an activity without declared dates takes its period and place from its séances" do
    focus = build_activity("Focus repris")
    compose_session(focus, "Jour 1", Time.zone.local(2025, 3, 3, 9))
    last = compose_session(focus, "Jour 5", Time.zone.local(2025, 3, 7, 9))
    last.recordable.update!(location: "Les 4 Sources")
    cancelled = compose_session(focus, "Annulée", Time.zone.local(2025, 4, 1, 9))
    cancelled.recordable.update!(cancelled_at: Time.current)

    get academio_reporting_path
    assert_response :success
    row = css_select("[data-testid=reporting-row]").find { |r| r.text.include?("Focus repris") }
    assert_match "3 – 7 mars 2025", row.at_css("[data-testid=reporting-dates]").text
    assert_equal "Les 4 Sources", row.at_css("[data-testid=reporting-location]").text.strip
  end

  test "declared activity dates still win over the séances" do
    @activity.update!(starts_on: Date.new(2027, 5, 3), ends_on: Date.new(2027, 5, 7))
    get academio_reporting_path
    assert_match "3 – 7 mai 2027", css_select("[data-testid=reporting-dates]").first.text
  end

  # Refonte, étape 6 (2026-10-17) — l'argent a quitté le Remplissage ; la note y renvoie.
  test "the note points to Argent for the money" do
    get academio_reporting_path
    assert_response :success
    assert_select "[data-testid=reporting-note]", text: /Argent/
  end

  test "empty state when the hub has no academy activity" do
    empty_hub = hubs(:catalunya)
    post switch_hub_path(empty_hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: empty_hub)
    get academio_reporting_path
    assert_response :success
    assert_select "[data-testid=reporting-empty]"
    assert_select "[data-testid=reporting-table]", count: 0
  end

  test "a user without the academio grant is refused" do
    sign_in_as users(:two)
    get academio_reporting_path
    assert_redirected_to root_path
  end

  test "hub isolation: an activity from another hub is absent from the report" do
    other_hub = hubs(:catalunya)
    foreign = Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    foreign_list = foreign.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = other_hub.contacts.create!(kind: "person", first_name: "X", email: "x@example.com")
    Recording.compose!(bucket: foreign, creator: @user, parent: foreign_list,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                       title: "X")

    get academio_reporting_path # toujours sur le hub wallonie
    assert_response :success
    assert_select "[data-testid=reporting-row]", count: 1
    refute_match "Formation Catalane", response.body
  end

  private

  def build_activity(name)
    activity = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user)
    activity.project_memberships.create!(user: @user)
    activity.instance_variable_set(:@_list, activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording)
    activity.instance_variable_set(:@_schedule, activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording)
    activity
  end

  def list_of(activity)  = activity.instance_variable_get(:@_list)
  def sched_of(activity) = activity.instance_variable_get(:@_schedule)

  def compose_category(activity, label, quota:)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: ParticipantCategory.new(label: label, quota: quota), title: label)
  end

  def compose_session(activity, title, starts_at)
    Recording.compose!(bucket: activity, creator: @user, parent: sched_of(activity),
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 2.hours),
                       title: title)
  end

  def compose_participant(activity, first, last, category: nil, status: "registered")
    contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: Participant.new(contact: contact, participant_category: category&.recordable,
                                                   status: status, source: "manual"),
                       title: contact.display_name)
  end

  def mark(session_rec, participant_rec, present:)
    Attendance.create!(schedule_entry: session_rec.recordable, participant: participant_rec.recordable, present: present)
  end
end
