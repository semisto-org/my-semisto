require "test_helper"

# #1033 (ISC-884/885) — LE POINTAGE ENTRE DANS LE FIL D'ACTIVITÉ.
#
# Michael, 2026-09-02 : « pour un jour, un résumé des timesheets créés (qui, et
# le nombre d'heures/personne + heures totale) […] et si rien ne s'est passé sur
# Terranova mais qu'il y a quand même eu des timesheets enregistrés à une date,
# il faut afficher la section pour cette date. »
#
# Le fil racontait ce qui avait été TOUCHÉ, jamais le temps qui y avait été
# passé — et une journée de travail sans modification dans Terranova n'existait
# tout simplement pas dans le fil.
class ActivityClockingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other_one)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # ── ISC-884 — l'encart ────────────────────────────────────────────────────

  test "ISC-884 : une journée porte les heures par personne et le total du jour" do
    pointer!(@user,  3.5, 2.days.ago.to_date)
    pointer!(@user,  1.5, 2.days.ago.to_date) # deux lignes, une seule pastille
    pointer!(@other_one, 2.0, 2.days.ago.to_date)
    evenement!("Point météo", @user, 2.days.ago)

    get activity_feed_path
    assert_response :success

    assert_select "[data-testid=activity-pointage]", 1
    people = css_select("[data-testid=activity-pointage-person]")
    assert_equal 2, people.size, "une pastille par PERSONNE, pas par ligne de pointage"
    assert_match I18n.t("ui.activity_pointage_label"), response.body

    hours = css_select("[data-testid=activity-pointage-hours]").map { |n| n.text.strip }
    assert_includes hours, "5 h",   "les deux lignes de Michael sont additionnées : 3,5 + 1,5"
    assert_includes hours, "2 h"
    assert_equal "7 h", css_select("[data-testid=activity-pointage-total] span").first.text.strip,
      "le total du jour est la somme des personnes"
  end

  test "ISC-884 : l'encart dit les heures, et RIEN d'autre" do
    pointer!(@user, 3.0, 1.day.ago.to_date, description: "Réunion de chantier à Beauvechain",
             kilometers: 42, phase: "conception")

    get activity_feed_path
    callout = css_select("[data-testid=activity-pointage]").first.to_html
    assert_no_match "Réunion de chantier", callout, "ni description"
    assert_no_match "42", callout, "ni kilomètres"
    assert_no_match "Cercle IT", callout, "ni projet — c'est un résumé"
  end

  test "ISC-884 : l'agrégation se fait EN BASE — une requête, quel que soit le nombre de jours" do
    10.times { |i| pointer!(@user, 1.0, (i + 1).days.ago.to_date) }
    10.times { |i| pointer!(@other_one, 2.0, (i + 1).days.ago.to_date) }

    summary = Reports::TimesheetDaySummary.new(user: @user, hub: @hub)
    queries = count_queries { summary.by_date }

    assert_equal 10, summary.by_date.size, "dix journées agrégées"
    # Deux requêtes de LECTURE (les heures groupées, puis les personnes), plus la
    # requête d'appartenance que `Recording.visible_to` pose pour borner aux
    # projets accessibles. Le seuil garde l'ordre de grandeur : il est INDÉPENDANT
    # du nombre de journées — c'est exactement ce que « en base, pas en Ruby ligne
    # à ligne » veut dire.
    assert_operator queries, :<=, 3,
      "un compte constant, jamais une requête par jour (#{queries} pour 10 journées)"
  end

  test "ISC-884 : un pointage d'un autre hub n'apparaît jamais" do
    other_hub = hubs(:catalunya)
    other_hub.memberships.find_by(user: @user) ||
      other_hub.memberships.create!(user: @user, role: "admin")
    elsewhere = Project.create!(hub: other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    elsewhere.project_memberships.create!(user: @user)
    pointer!(@user, 8.0, 1.day.ago.to_date, project: elsewhere)

    summary = Reports::TimesheetDaySummary.new(user: @user, hub: @hub)
    assert_empty summary.by_date, "l'isolation hub est en SQL, pas un filtrage après coup"
  end

  test "ISC-884 : la visibilité PAR PROJET s'applique — un projet sur invitation ne fuit pas" do
    secret = Project.create!(hub: @hub, name: "Chantier confidentiel", kind: "circle",
                             creator: @other_one, access: "invite_only")
    secret.project_memberships.create!(user: @other_one)
    pointer!(@other_one, 6.0, 1.day.ago.to_date, project: secret)

    # `users(:two)`, membre, voit ses heures.
    views_by_member = Reports::TimesheetDaySummary.new(user: @other_one, hub: @hub).by_date
    assert_equal 6.0, views_by_member[1.day.ago.to_date].total

    # `users(:one)`, non membre de CE projet, ne les voit pas — sauf s'il est
    # admin du hub, auquel cas la règle de `Recording.visible_to` le veut ainsi.
    membership = @hub.memberships.find_by(user: @user)
    membership.update_column(:role, "member")
    views_by_third_party = Reports::TimesheetDaySummary.new(user: @user, hub: @hub).by_date
    assert_empty views_by_third_party, "la même règle que partout : `Recording.visible_to`"
  end

  test "ISC-884 : les filtres projet et personne réduisent l'encart" do
    other_project = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user)
    other_project.project_memberships.create!(user: @user)
    pointer!(@user,  4.0, 1.day.ago.to_date)
    pointer!(@other_one, 3.0, 1.day.ago.to_date)
    pointer!(@user,  1.0, 1.day.ago.to_date, project: other_project)

    get activity_feed_path
    assert_equal "8 h", displayed_total, "sans filtre : tout le hub visible"

    get activity_feed_path(person_id: @other_one.id)
    assert_equal "3 h", displayed_total, "filtré sur une personne : ses heures à elle"

    get activity_feed_path(project_id: other_project.id)
    assert_equal "1 h", displayed_total, "filtré sur un projet : les heures de ce projet"
  end

  test "ISC-884 : le filtre TEXTE éteint l'encart plutôt que d'afficher un total qui ment" do
    pointer!(@user, 4.0, 1.day.ago.to_date)
    evenement!("Point météo", @user, 1.day.ago)

    get activity_feed_path(q: "météo")
    assert_response :success
    assert_select "[data-testid=activity-pointage]", 0,
      "un pointage n'a pas d'objet touché à faire correspondre à un terme"
  end

  # ── ISC-885 — l'union des sources ─────────────────────────────────────────

  test "ISC-885 : une date SANS aucun événement mais AVEC des heures rend sa section" do
    pointer!(@user, 6.5, 4.days.ago.to_date)
    evenement!("Point météo", @user, 1.day.ago)

    get activity_feed_path
    assert_response :success

    days = css_select("[data-testid=activity-day]")
    assert_equal 2, days.size, "la journée pointée existe, alors qu'aucun événement ne l'a créée"

    clocked = days.last.to_html
    assert_match "6,5 h", clocked, "avec son encart"
    assert_match I18n.t("ui.activity_day_no_event"), clocked,
      "et un état honnête pour la partie activité"
    assert_no_match "activity-actors", clocked,
      "pas de « 0 personne active » : des gens ont travaillé, c'est l'encart qui le dit"
  end

  test "ISC-885 : la règle du silence compte l'union, pas les seuls événements" do
    evenement!("Récent", @user, 1.day.ago)
    pointer!(@user, 2.0, 6.days.ago.to_date)   # rompt le vide
    evenement!("Ancien", @user, 12.days.ago)

    get activity_feed_path
    silences = css_select("[data-testid=activity-silence]").map { |n| n.text.strip }
    assert_equal [ I18n.t("ui.activity_silence", count: 1),  # aujourd'hui → hier
                   I18n.t("ui.activity_silence", count: 4),  # hier → J-6
                   I18n.t("ui.activity_silence", count: 5) ], # J-6 → J-12
                 silences,
      "le fil n'annonce plus un vide de dix jours qu'un jour pointé vient de rompre"
  end

  test "ISC-885 : « Mon activité » ne change pas — l'ajout est opt-in" do
    pointer!(@user, 5.0, 1.day.ago.to_date)
    evenement!("Point météo", @user, 1.day.ago)

    get my_activity_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=activity-pointage]", 0, "la page complète reste telle quelle"

    get my_activity_tray_path
    assert_response :success
    assert_select "[data-testid=activity-pointage]", 0, "le panneau de la My Bar aussi"
  end

  test "ISC-885 : `build_days` sans `pointages:` rend exactement ce qu'il rendait" do
    controller = ActivityController.new
    events = [] # aucun événement : la forme suffit à prouver l'opt-in
    Current.set(user: @user) do
      assert_equal [], controller.send(:build_days, events)
      assert_equal [], controller.send(:build_days, events, clockings: nil)
    end
  end

  # ── ISC-885 — la pagination par curseur ───────────────────────────────────

  test "ISC-885 : la tranche suivante ne duplique ni ne saute une journée pointée" do
    # 100 événements sur UNE journée (J-1) : la première tranche s'arrête donc
    # exactement à cette date, et la suivante reprend au même jour.
    100.times { |i| evenement!("Ligne #{i}", @user, 1.day.ago - i.minutes) }
    evenement!("Vieux", @user, 20.days.ago)
    pointer!(@user, 3.0, 1.day.ago.to_date)    # journée à cheval sur la frontière
    pointer!(@user, 4.0, 10.days.ago.to_date)  # journée pointée SEULE, dans le trou

    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=activity-pointage]", 1, "la journée de la frontière porte son encart UNE fois"
    assert_match "3 h", response.body
    assert_no_match "4 h", response.body,
      "la journée pointée du trou appartient à la tranche suivante, pas à celle-ci"

    rest = css_select("turbo-frame[src*='/activity/page']").first
    assert rest, "le cadre de la tranche suivante est posé"

    get rest["src"]
    assert_response :success
    callouts = css_select("[data-testid=activity-pointage]")
    assert_equal 1, callouts.size,
      "la journée coupée par la frontière ne réaffiche PAS son encart (continuation)"
    assert_match "4 h", callouts.first.to_html,
      "et la journée pointée du trou, elle, apparaît enfin — ni doublon ni saut"
  end

  private

  def displayed_total
    css_select("[data-testid=activity-pointage-total] span").first&.text.to_s.strip
  end

  def pointer!(user, hours, day, project: nil, description: nil, kilometers: 0, phase: nil)
    sheet = Timesheet.new(user: user, worked_on: day, hours: hours, billable: true,
                          description: description, kilometers: kilometers, phase: phase)
    Recording.compose!(bucket: project || @project, creator: user, recordable: sheet,
                       title: "#{user.display_name} — #{hours} h")
  end

  def evenement!(title, actor, at_time)
    rec = Recording.compose!(bucket: @project, creator: actor, parent: @board,
                             recordable: Message.new, title: title)
    Event.create!(actor: actor, bucket: @project, target: rec, action: "created", created_at: at_time)
  end

  # Compte les requêtes SQL réelles d'un bloc (hors CACHE, SCHEMA, TRANSACTION).
  def count_queries
    n = 0
    subscription = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      n += 1 unless payload[:name].to_s.in?([ "SCHEMA", "TRANSACTION", "CACHE" ]) || payload[:cached]
    end
    yield
    n
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end
end
