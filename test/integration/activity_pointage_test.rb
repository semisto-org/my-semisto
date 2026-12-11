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
class ActivityPointageTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @autre)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # ── ISC-884 — l'encart ────────────────────────────────────────────────────

  test "ISC-884 : une journée porte les heures par personne et le total du jour" do
    pointer!(@user,  3.5, 2.days.ago.to_date)
    pointer!(@user,  1.5, 2.days.ago.to_date) # deux lignes, une seule pastille
    pointer!(@autre, 2.0, 2.days.ago.to_date)
    evenement!("Point météo", @user, 2.days.ago)

    get activity_feed_path
    assert_response :success

    assert_select "[data-testid=activity-pointage]", 1
    personnes = css_select("[data-testid=activity-pointage-person]")
    assert_equal 2, personnes.size, "une pastille par PERSONNE, pas par ligne de pointage"
    assert_match I18n.t("ui.activity_pointage_label"), response.body

    heures = css_select("[data-testid=activity-pointage-hours]").map { |n| n.text.strip }
    assert_includes heures, "5 h",   "les deux lignes de Michael sont additionnées : 3,5 + 1,5"
    assert_includes heures, "2 h"
    assert_equal "7 h", css_select("[data-testid=activity-pointage-total] span").first.text.strip,
      "le total du jour est la somme des personnes"
  end

  test "ISC-884 : l'encart dit les heures, et RIEN d'autre" do
    pointer!(@user, 3.0, 1.day.ago.to_date, description: "Réunion de chantier à Beauvechain",
             kilometers: 42, phase: "conception")

    get activity_feed_path
    encart = css_select("[data-testid=activity-pointage]").first.to_html
    assert_no_match "Réunion de chantier", encart, "ni description"
    assert_no_match "42", encart, "ni kilomètres"
    assert_no_match "Cercle IT", encart, "ni projet — c'est un résumé"
  end

  test "ISC-884 : l'agrégation se fait EN BASE — une requête, quel que soit le nombre de jours" do
    10.times { |i| pointer!(@user, 1.0, (i + 1).days.ago.to_date) }
    10.times { |i| pointer!(@autre, 2.0, (i + 1).days.ago.to_date) }

    resume = Reports::TimesheetDaySummary.new(user: @user, hub: @hub)
    requetes = compter_requetes { resume.by_date }

    assert_equal 10, resume.by_date.size, "dix journées agrégées"
    # Deux requêtes de LECTURE (les heures groupées, puis les personnes), plus la
    # requête d'appartenance que `Recording.visible_to` pose pour borner aux
    # projets accessibles. Le seuil garde l'ordre de grandeur : il est INDÉPENDANT
    # du nombre de journées — c'est exactement ce que « en base, pas en Ruby ligne
    # à ligne » veut dire.
    assert_operator requetes, :<=, 3,
      "un compte constant, jamais une requête par jour (#{requetes} pour 10 journées)"
  end

  test "ISC-884 : un pointage d'un autre hub n'apparaît jamais" do
    autre_hub = hubs(:catalunya)
    autre_hub.memberships.find_by(user: @user) ||
      autre_hub.memberships.create!(user: @user, role: "admin")
    ailleurs = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "circle", creator: @user)
    ailleurs.project_memberships.create!(user: @user)
    pointer!(@user, 8.0, 1.day.ago.to_date, project: ailleurs)

    resume = Reports::TimesheetDaySummary.new(user: @user, hub: @hub)
    assert_empty resume.by_date, "l'isolation hub est en SQL, pas un filtrage après coup"
  end

  test "ISC-884 : la visibilité PAR PROJET s'applique — un projet sur invitation ne fuit pas" do
    secret = Project.create!(hub: @hub, name: "Chantier confidentiel", kind: "circle",
                             creator: @autre, access: "invite_only")
    secret.project_memberships.create!(user: @autre)
    pointer!(@autre, 6.0, 1.day.ago.to_date, project: secret)

    # `users(:two)`, membre, voit ses heures.
    vues_par_membre = Reports::TimesheetDaySummary.new(user: @autre, hub: @hub).by_date
    assert_equal 6.0, vues_par_membre[1.day.ago.to_date].total

    # `users(:one)`, non membre de CE projet, ne les voit pas — sauf s'il est
    # admin du hub, auquel cas la règle de `Recording.visible_to` le veut ainsi.
    membership = @hub.memberships.find_by(user: @user)
    membership.update_column(:role, "member")
    vues_par_tiers = Reports::TimesheetDaySummary.new(user: @user, hub: @hub).by_date
    assert_empty vues_par_tiers, "la même règle que partout : `Recording.visible_to`"
  end

  test "ISC-884 : les filtres projet et personne réduisent l'encart" do
    autre_projet = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user)
    autre_projet.project_memberships.create!(user: @user)
    pointer!(@user,  4.0, 1.day.ago.to_date)
    pointer!(@autre, 3.0, 1.day.ago.to_date)
    pointer!(@user,  1.0, 1.day.ago.to_date, project: autre_projet)

    get activity_feed_path
    assert_equal "8 h", total_affiche, "sans filtre : tout le hub visible"

    get activity_feed_path(person_id: @autre.id)
    assert_equal "3 h", total_affiche, "filtré sur une personne : ses heures à elle"

    get activity_feed_path(project_id: autre_projet.id)
    assert_equal "1 h", total_affiche, "filtré sur un projet : les heures de ce projet"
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

    jours = css_select("[data-testid=activity-day]")
    assert_equal 2, jours.size, "la journée pointée existe, alors qu'aucun événement ne l'a créée"

    pointee = jours.last.to_html
    assert_match "6,5 h", pointee, "avec son encart"
    assert_match I18n.t("ui.activity_day_no_event"), pointee,
      "et un état honnête pour la partie activité"
    assert_no_match "activity-actors", pointee,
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
    controleur = ActivityController.new
    evenements = [] # aucun événement : la forme suffit à prouver l'opt-in
    Current.set(user: @user) do
      assert_equal [], controleur.send(:build_days, evenements)
      assert_equal [], controleur.send(:build_days, evenements, pointages: nil)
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

    suite = css_select("turbo-frame[src*='/activity/page']").first
    assert suite, "le cadre de la tranche suivante est posé"

    get suite["src"]
    assert_response :success
    encarts = css_select("[data-testid=activity-pointage]")
    assert_equal 1, encarts.size,
      "la journée coupée par la frontière ne réaffiche PAS son encart (continuation)"
    assert_match "4 h", encarts.first.to_html,
      "et la journée pointée du trou, elle, apparaît enfin — ni doublon ni saut"
  end

  private

  def total_affiche
    css_select("[data-testid=activity-pointage-total] span").first&.text.to_s.strip
  end

  def pointer!(user, hours, jour, project: nil, description: nil, kilometers: 0, phase: nil)
    sheet = Timesheet.new(user: user, worked_on: jour, hours: hours, billable: true,
                          description: description, kilometers: kilometers, phase: phase)
    Recording.compose!(bucket: project || @project, creator: user, recordable: sheet,
                       title: "#{user.display_name} — #{hours} h")
  end

  def evenement!(titre, acteur, quand)
    rec = Recording.compose!(bucket: @project, creator: acteur, parent: @board,
                             recordable: Message.new, title: titre)
    Event.create!(actor: acteur, bucket: @project, target: rec, action: "created", created_at: quand)
  end

  # Compte les requêtes SQL réelles d'un bloc (hors CACHE, SCHEMA, TRANSACTION).
  def compter_requetes
    n = 0
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      n += 1 unless payload[:name].to_s.in?([ "SCHEMA", "TRANSACTION", "CACHE" ]) || payload[:cached]
    end
    yield
    n
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement)
  end
end
