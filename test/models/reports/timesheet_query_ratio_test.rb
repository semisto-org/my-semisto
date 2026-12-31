require "test_helper"

# #747 — les agrégats du ratio « facturé vs bénévole ». Une seule source de
# calcul pour les trois écrans qui l'affichent ; c'est elle qu'on éprouve ici.
class Reports::TimesheetQueryRatioTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @project = followed_project("Chantier")
  end

  def followed_project(name, tracking: true)
    p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @user, time_tracking_enabled: tracking)
    p.project_memberships.find_or_create_by!(user: @user)
    p
  end

  def heure(hours:, billable:, worked_on: Date.current, rate_cents: nil, user: @user, project: @project)
    Recording.compose!(bucket: project, creator: user, parent: nil,
                       recordable: Timesheet.new(user: user, hours: hours, billable: billable,
                                                 worked_on: worked_on, rate_cents: rate_cents),
                       title: "temps")
  end

  # `tracked_only: true` — le régime des écrans MEMBRE (« Mes heures », profil).
  # Le Reporting, lui, ne l'applique pas : `time_tracking_enabled` vaut `false`
  # par défaut, et l'activer partout viderait son écran. L'écart est explicite.
  def request_query(from: 2.years.ago.to_date, to: Date.current, person: @user, tracked_only: true)
    Reports::TimesheetQuery.new(user: @user, hub: @hub, from: from, to: to,
                                person: person, tracked_only: tracked_only)
  end

  test "part facturée, heures des deux côtés, et valorisation des seules heures tarifées" do
    heure(hours: 6, billable: true, rate_cents: 5_000)   # 6 h × 50 € = 300 €
    heure(hours: 2, billable: true)                       # facturable SANS taux
    heure(hours: 2, billable: false)                      # bénévole

    q = request_query
    assert_equal 10.0, q.total_hours
    assert_equal 8.0, q.billable_hours
    assert_equal 2.0, q.volunteer_hours
    assert_equal 80, q.billable_share
    assert q.valued?
    assert_equal 30_000, q.billable_value_cents, "seules les heures TARIFÉES entrent dans l'euro"
    assert_equal 6.0, q.valued_hours, "l'assiette de l'euro n'est pas le total facturable"
  end

  test "aucune heure : la part est nil, pas zéro" do
    q = request_query
    assert_nil q.billable_share, "« 0 % facturé » sur une période vide serait faux — rien n'a été ni facturé ni donné"
    assert_equal 0.0, q.total_hours
    assert_not q.valued?
  end

  test "100 % facturé, puis 100 % bénévole — jamais de division par zéro" do
    heure(hours: 4, billable: true)
    assert_equal 100, request_query.billable_share

    Recording.where(recordable_type: "Timesheet").find_each(&:destroy)
    heure(hours: 4, billable: false)
    assert_equal 0, request_query.billable_share
  end

  test "aucune entrée tarifée : pas de ligne € du tout" do
    heure(hours: 4, billable: true)
    q = request_query
    assert_not q.valued?, "« 0 € » sur du travail non chiffré dirait qu'il ne vaut rien"
    assert_equal 0, q.billable_value_cents
  end

  test "la PLAGE borne les agrégats" do
    heure(hours: 5, billable: true, worked_on: Date.current)
    heure(hours: 5, billable: false, worked_on: 18.months.ago.to_date)

    q = request_query(from: 1.month.ago.to_date, to: Date.current)
    assert_equal 5.0, q.total_hours
    assert_equal 100, q.billable_share
  end

  test "#112 — un projet au suivi du temps DÉSACTIVÉ ne compte nulle part" do
    heure(hours: 5, billable: true)
    heure(hours: 99, billable: false, project: followed_project("Sans suivi", tracking: false))

    assert_equal 5.0, request_query.total_hours,
      "les heures d'un projet au suivi coupé ne fuient pas dans le ratio du membre"
    # Et sans la règle — le régime du Reporting — elles comptent, comme avant.
    assert_equal 104.0, request_query(tracked_only: false).total_hours
  end

  test "la personne borne les agrégats" do
    heure(hours: 5, billable: true)
    heure(hours: 100, billable: false, user: @other_one)
    assert_equal 5.0, request_query(person: @user).total_hours
  end
end
