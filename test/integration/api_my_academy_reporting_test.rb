require "test_helper"

# v2 : l'onglet Reporting de l'Academy (`GET /api/v1/my/academy/reporting/finances`
# et `/occupancy`), pour les écrans React `/app/academy/reporting/…`. Les mêmes
# services que les écrans v1 `/academio/finances` et `/academio/reporting`, la
# même garde (le grant `academio` dans le hub courant), rien d'un autre hub.
class ApiMyAcademyReportingTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    @type = @hub.training_types.create!(name: "Stage", color: "#EF4444")
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def activity!(name, hub: @hub, type: @type, places: nil, starts_on: nil, status: "confirmed")
    project = Project.create!(hub: hub, name: name, kind: "academy", academy_status: status, registration_mode: "open",
                             creator: @me, training_type: (hub == @hub ? type : nil), max_participants: places.to_i,
                             starts_on: starts_on)
    project.project_memberships.create!(user: @me)
    project
  end

  def list(project)
    project.tools.find_by(kind: "participant_list")&.root_recording ||
      project.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
  end

  def register!(project, first_name, status: "registered", category: nil)
    contact = project.hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple",
                                          email: "#{first_name.downcase}#{SecureRandom.hex(2)}@exemple.org")
    Recording.compose!(bucket: project, creator: @me, parent: list(project),
                       recordable: Participant.new(contact: contact, status: status, source: "manual", participant_category: category),
                       title: first_name).recordable
  end

  def rate!(project, first_name, price)
    category = Recording.compose!(bucket: project, creator: @me, parent: list(project),
                                   recordable: ParticipantCategory.new(label: "Adulte #{first_name}", price_cents: price)).recordable
    register!(project, first_name, category: category)
  end

  def class_session!(project, start)
    calendar = project.tools.find_by(kind: "schedule")&.root_recording ||
                 project.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
    Recording.compose!(bucket: project, creator: @me, parent: calendar,
                       recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 2.hours), title: "Séance").recordable
  end

  def read(what)
    get "/api/v1/my/academy/reporting/#{what == "remplissage" ? "occupancy" : what}"
    assert_response :success
    JSON.parse(response.body).fetch(what == "remplissage" ? "academy_filling" : "academy_#{what}")
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  # ── Finances ──────────────────────────────────────────────────────────────

  test "finances : les montants sont ceux du service v1, au centime" do
    project = activity!("Forêt comestible d'automne")
    pa = register!(project, "Lea")
    pa.payments.create!(amount_cents: 10_000, status: "paid", kind: "full")
    pa.payments.create!(amount_cents: 2_000, status: "pending", kind: "balance")
    @hub.expenses.create!(name: "Location salle", amount_excl_vat_euros: "40", vat_rate: "0",
                          payment_type: "bank_transfer", status: "paid", project: project)
    @hub.revenues.create!(name: "Subside", amount_excl_vat_euros: "30", vat_rate: "0",
                          payment_method: "bank_transfer", status: "received", project: project)

    f = read("finances")
    v1 = Academio::FinancialReport.new(@hub)
    assert_equal v1.totals[:net_cents], f.dig("totals", "balance_cents")
    assert_equal 9_000, f.dig("totals", "balance_cents")
    assert_equal 13_000, f.dig("totals", "revenues_cents")
    assert_equal 4_000, f.dig("totals", "expenses_cents")
    assert_equal v1.money_status[:paid_cents], f.dig("status", "collected_cents")
    assert f["money_moved"]
    assert_not f["empty"]

    row = f["by_activity"].sole
    assert_equal({ "id" => project.id, "name" => "Forêt comestible d'automne", "type" => "Stage",
                   "registrations_cents" => 10_000, "pending_cents" => 2_000, "other_revenues_cents" => 3_000,
                   "expenses_cents" => 4_000, "balance_cents" => 9_000, "shared_pot" => nil,
                   "season" => nil, "finished" => false, "shared_cents" => 0, "available_cents" => 9_000 },
                 row.except("url"))
    assert_match %r{\A/}, row["url"]
    type = f["by_type"].sole
    assert_equal({ "id" => @type.id, "name" => "Stage", "color" => "#EF4444" }, type["type"])
    assert_equal [ 1, 13_000, 4_000, 9_000 ], type.values_at("activities", "revenues_cents", "expenses_cents", "balance_cents")
  end

  test "finances : le pot commun d'une activité sous règle, estimé tant que le bilan est ouvert" do
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by!(canonical_key: "academy")
    @hub.contribution_rules.create!(pole: pole, rate_percent: 50, effective_from: Date.new(2026, 10, 8))
    project = activity!("Taille d'hiver", starts_on: Date.new(2026, 11, 14))
    register!(project, "Ada").payments.create!(amount_cents: 60_000, status: "paid", kind: "full", paid_at: Time.zone.local(2026, 11, 1, 10))
    @hub.expenses.create!(name: "Formateur", amount_excl_vat_euros: "200", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 15), project: project)

    f = read("finances")
    assert_equal({ "paid_cents" => 0, "closed_balances" => 0, "estime_cents" => 20_000, "open_balances" => 1 }, f["shared_pot"])
    assert_equal({ "cents" => 20_000, "closing" => false }, f["by_activity"].sole["shared_pot"])
  end

  test "finances: what each season leaves to pay a coordinator" do
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by!(canonical_key: "academy")
    @hub.contribution_rules.create!(pole: pole, rate_percent: 50, effective_from: Date.new(2026, 10, 8))
    paid = lambda do |project, first_name, cents|
      register!(project, first_name).payments.create!(amount_cents: cents, status: "paid", kind: "full")
      project
    end
    spent = lambda do |name, euros, **owner|
      @hub.expenses.create!(name: name, amount_excl_vat_euros: euros, vat_rate: "0", payment_type: "bank_transfer", status: "paid", **owner)
    end
    travel_to Time.zone.local(2026, 12, 30, 12) do
      long_course = paid.(activity!("Cursus", starts_on: Date.new(2025, 9, 20)), "Ada", 100_000)
      long_course.update!(ends_on: Date.new(2026, 6, 20))
      spent.("Formateur", "300", project: long_course)
      # Its last day is in August: same season; the next day opens another one.
      paid.(activity!("Greffe", starts_on: Date.new(2026, 8, 31)), "Bob", 5_000)
      paid.(activity!("Taille", starts_on: Date.new(2026, 11, 14)), "Eve", 20_000)
      paid.(activity!("Focus mars", starts_on: Date.new(2027, 3, 1)), "Zoe", 40_000)
      # The coordinator's own pay, on the pole and on no activity: never deducted.
      spent.("Prestations de coordination", "900", pole: pole)

      seasons = read("finances")["seasons"]
      assert_equal [ [ 2026, "2026-2027", false, false ], [ 2025, "2025-2026", true, true ] ],
                   seasons.map { |s| s.values_at("year", "label", "over", "default") }
      current, last = seasons
      assert_equal({ "activities" => 2, "revenue_cents" => 105_000, "expenses_cents" => 30_000, "shared_cents" => 0, "available_cents" => 75_000 }, last["finished"])
      assert_equal 0, last.dig("upcoming", "activities")
      # Under the common pot rule, half is left; the March session is not earned yet.
      assert_equal({ "activities" => 1, "revenue_cents" => 20_000, "expenses_cents" => 0, "shared_cents" => 10_000, "available_cents" => 10_000 }, current["finished"])
      assert_equal [ 1, 40_000 ], current["upcoming"].values_at("activities", "revenue_cents")
      assert_equal [ [ "Stage", 75_000 ] ], last["by_type"].map { |t| [ t.dig("type", "name"), t["available_cents"] ] }
    end
  end

  test "finances : rien n'a circulé ni n'est dû, l'état vide sans tableaux de zéros" do
    activity!("Taille d'hiver")
    f = read("finances")
    assert f["empty"]
    assert_not f["money_moved"]
    assert_empty f["by_activity"]
    assert_empty f["by_type"]
    assert_equal "/app/administration/expenses", f.dig("links", "administration_expenses")
  end

  test "finances : le reste à encaisser, quand rien n'est encore payé" do
    project = activity!("Greffe")
    rate = Recording.compose!(bucket: project, creator: @me, parent: list(project),
                               recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 35_000), title: "Plein tarif").recordable
    register!(project, "Bob", status: "confirmed", category: rate)
    f = read("finances")
    v1 = Academio::FinancialReport.new(@hub)
    assert_not f["empty"]
    assert_not f["money_moved"]
    assert_equal v1.totals[:outstanding_cents], f.dig("totals", "remainder_to_collect_cents")
    remainder = f["remainder_to_collect"].sole
    assert_equal project.id, remainder["id"]
    assert_equal v1.outstanding_rows.sole[:outstanding_cents], remainder["remainder_cents"]
    assert remainder["remainder_cents"].positive?
  end

  test "finances : encaissé, attendu et en retard en tête, le retard par activité, la plus en retard d'abord" do
    # Session à venir : un acompte payé (attendu = le solde), un acompte absent depuis 3 jours (en retard).
    future = activity!("Focus novembre", starts_on: 20.days.from_now.to_date)
    future.update!(ends_on: future.starts_on)
    rate!(future, "Anne", 9000).payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    travel_to(3.days.ago) { rate!(future, "Paul", 9000) }
    # Une inscription de l'heure : sa place est encore tenue, son acompte pas encore en retard.
    rate!(future, "Sofia", 9000)
    # Session commencée : le solde restant est en retard.
    past = activity!("Taille octobre", starts_on: 2.days.ago.to_date)
    past.update!(ends_on: past.starts_on)
    rate!(past, "Lucas", 5000).payments.create!(amount_cents: 2000, status: "paid", kind: "deposit")

    f = read("finances")
    assert_equal 5_000, f.dig("status", "collected_cents")
    assert_equal 15_000, f.dig("status", "expected_cents"), "60 € (solde d'Anne) + 90 € (Sofia, place encore tenue)"
    assert_equal 12_000, f.dig("status", "overdue_cents"), "90 € (acompte de Paul) + 30 € (solde de Lucas)"
    assert_equal 2, f.dig("status", "overdue_people")
    overdue = f["remainder_to_collect"].select { |r| r["overdue_cents"].positive? }
    assert_equal 2, overdue.size
    assert_equal future.id, f["remainder_to_collect"].first["id"], "la session au plus gros retard vient en tête"
    v1 = Academio::FinancialReport.new(@hub).money_status
    assert_equal [ v1[:upcoming_cents], v1[:late_cents], v1[:late_count] ],
                 f["status"].values_at("expected_cents", "overdue_cents", "overdue_people")
  end

  test "finances : rien en retard, le bloc statut est à zéro" do
    future = activity!("Focus novembre", starts_on: 20.days.from_now.to_date)
    rate!(future, "Anne", 9000).payments.create!(amount_cents: 9000, status: "paid", kind: "full")

    f = read("finances")
    assert_equal [ 0, 0 ], f["status"].values_at("overdue_cents", "overdue_people")
    assert_empty f["remainder_to_collect"]
  end

  test "finances : une session annulée n'attend rien et n'est jamais en retard" do
    cancelled = activity!("Cursus annulé", starts_on: 5.days.ago.to_date)
    cancelled.update!(ends_on: cancelled.starts_on)
    rate!(cancelled, "Anne", 360_000).payments.create!(amount_cents: 35_000, status: "refunded", kind: "deposit", refunded_at: Time.current)
    rate!(cancelled, "Paul", 360_000)
    cancelled.update!(academy_status: "cancelled")

    f = read("finances")
    assert_equal [ 0, 0, 0 ], f["status"].values_at("expected_cents", "overdue_cents", "overdue_people")
    assert_equal 0, f.dig("totals", "expected_cents")
    assert_empty f["remainder_to_collect"]
  end

  # 250 (Alice) + 150 (Bob) + 300 (pack d'Alice) = 700 € attendus ; Carl (annulé) et son pack sont exclus.
  def activity_with_packs!
    project = activity!("Formation packs")
    full = Recording.compose!(bucket: project, creator: @me, parent: list(project),
                               recordable: ParticipantCategory.new(label: "Plein", price_cents: 25_000), title: "Plein").recordable
    reduced = Recording.compose!(bucket: project, creator: @me, parent: list(project),
                                recordable: ParticipantCategory.new(label: "Réduit", price_cents: 15_000), title: "Réduit").recordable
    alice = register!(project, "Alice", category: full)
    register!(project, "Bob", status: "confirmed", category: reduced)
    carl = register!(project, "Carl", status: "cancelled", category: full)
    pack = Recording.compose!(bucket: project, creator: @me, parent: list(project),
                              recordable: TrainingPack.new(name: "Pack duo", price_cents: 30_000), title: "Pack duo").recordable
    alice.registration_packs.create!(training_pack: pack)
    carl.registration_packs.create!(training_pack: pack)
    [ project, alice ]
  end

  test "finances : l'attendu est le tarif des inscrits plus les packs, les annulés exclus" do
    project, = activity_with_packs!

    f = read("finances")
    assert_equal 70_000, f.dig("totals", "expected_cents")
    assert_equal 70_000, f.dig("totals", "remainder_to_collect_cents"), "rien d'encaissé : tout reste à encaisser"
    remainder = f["remainder_to_collect"].sole
    assert_equal [ project.id, 70_000, 0, 70_000 ], remainder.values_at("id", "expected_cents", "collected_cents", "remainder_cents")
    assert_not f["money_moved"], "un reste à encaisser n'exhume pas les tableaux de zéros"
    assert_empty f["by_activity"]
    assert_empty f["by_type"]
  end

  test "finances : ce qui est encaissé sort du reste à encaisser" do
    _project, alice = activity_with_packs!
    Payment.create!(participant: alice, amount_cents: 25_000, status: "paid")

    f = read("finances")
    assert_equal 45_000, f.dig("totals", "remainder_to_collect_cents")
    assert_equal 45_000, f["remainder_to_collect"].sole["remainder_cents"]
  end

  test "finances : les recettes d'un autre hub n'entrent pas dans l'attendu" do
    activity_with_packs!
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Autre", kind: "academy", creator: @me)
    root = elsewhere.install_tool!(kind: "participant_list", name: "P", creator: @me).root_recording
    category = Recording.compose!(bucket: elsewhere, creator: @me, parent: root,
                                   recordable: ParticipantCategory.new(label: "X", price_cents: 99_900), title: "X").recordable
    contact = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Z", email: "z-fin@exemple.org")
    Recording.compose!(bucket: elsewhere, creator: @me, parent: root,
                       recordable: Participant.new(contact: contact, participant_category: category, status: "registered", source: "manual"), title: "Z")

    f = read("finances")
    assert_equal 70_000, f.dig("totals", "remainder_to_collect_cents"), "les 999 € de l'autre hub n'apparaissent pas"
    assert_equal 1, f["remainder_to_collect"].size
  end

  test "les onglets : Reporting et ses sous-onglets mènent à la v2" do
    f = read("finances")
    reporting = f["tabs"].find { |o| o["key"] == "reporting" }
    assert_equal [ "Reporting", "/app/academy/reporting/finances" ], reporting.values_at("label", "url")
    assert_equal [ [ "finances", "Finances", "/app/academy/reporting/finances" ], [ "filling", "Remplissage", "/app/academy/reporting/occupancy" ],
                   [ "channels", "Canaux", "/app/academy/reporting/channels" ] ],
                 f["subtabs"].map { |o| o.values_at("key", "label", "url") }
    assert_equal "/app/academy", f["tabs"].first["url"]
  end

  # ── Remplissage ───────────────────────────────────────────────────────────

  test "remplissage : inscrits, places, remplissage, séances et présence, comme la v1" do
    project = activity!("Taille douce")
    cat = Recording.compose!(bucket: project, creator: @me, parent: list(project),
                             recordable: ParticipantCategory.new(label: "Standard", quota: 10), title: "Standard").recordable
    alice = register!(project, "Alice", category: cat)
    bob = register!(project, "Bob", status: "confirmed", category: cat)
    register!(project, "Carl", status: "cancelled")
    s1 = class_session!(project, 3.days.ago.change(hour: 10))
    s2 = class_session!(project, 2.days.ago.change(hour: 10))
    Attendance.create!(schedule_entry: s1, participant: alice, present: true)
    Attendance.create!(schedule_entry: s2, participant: alice, present: true)
    Attendance.create!(schedule_entry: s1, participant: bob, present: true)
    Attendance.create!(schedule_entry: s2, participant: bob, present: false)
    without_type = activity!("Atelier libre", type: nil, places: 5)

    r = read("remplissage")
    assert_equal({ "activities" => 2, "registrants" => 2, "filling" => 2.0 / 15, "presence" => 0.75 }, r["totals"])
    assert_equal [ "Stage", nil ], r["groups"].map { |g| g.dig("type", "name") }
    group = r["groups"].first
    assert_equal [ 1, 2, 10, 0.2 ], group.values_at("activities", "registrants", "places", "filling")
    row = group["rows"].sole
    assert_equal [ project.id, 2, 10, 0.2, 2, 0.75, false, 0 ],
                 row.values_at("id", "registrants", "places", "filling", "class_sessions", "presence", "canceled", "awaiting_deposit")
    assert_equal 3.days.ago.to_date.iso8601, row["from"]
    assert row["dates"].present?
    empty = r["groups"].last["rows"].sole
    assert_equal [ without_type.id, 0, 5, 0.0, 0, nil ], empty.values_at("id", "registrants", "places", "filling", "class_sessions", "presence")
    assert_nil empty["dates"]
    assert_equal "/app/academy/reporting/finances", r.dig("links", "finances")
  end

  # La présence se divisait par TOUTES les séances, futures comprises : « 0 % » n'était
  # pas une mesure mais un artefact de division. Sans séance évaluable : null, jamais 0.
  test "remplissage : aucune séance n'a eu lieu, la présence est nulle (jamais 0)" do
    future = activity!("Formation à venir")
    cat = Recording.compose!(bucket: future, creator: @me, parent: list(future),
                             recordable: ParticipantCategory.new(label: "Standard", quota: 10), title: "Standard").recordable
    register!(future, "Dalia", category: cat)
    class_session!(future, 20.days.from_now.change(hour: 9))

    r = read("remplissage")
    row = r["groups"].flat_map { |g| g["rows"] }.sole
    assert_equal 1, row["class_sessions"]
    assert_nil row["presence"], "aucune séance évaluable : pas de pourcentage de présence"
    assert_equal 0.1, row["filling"]
    assert_nil r.dig("totals", "presence")
  end

  test "remplissage : sans quota, le remplissage est nul, jamais une division par zéro" do
    without = activity!("Sans quota")
    register!(without, "Zoé")

    r = read("remplissage")
    row = r["groups"].flat_map { |g| g["rows"] }.sole
    assert_equal [ 1, 0 ], row.values_at("registrants", "places")
    assert_nil row["filling"]
    assert_nil r["groups"].first["filling"]
    assert_nil r.dig("totals", "filling")
  end

  test "remplissage : groupes par type (ordre alphabétique, sans type en dernier), puis par date (sans date en fin de groupe)" do
    registry = @hub.training_types.create!(name: "Greffe", color: TrainingType::COLORS.first)
    focus = @hub.training_types.create!(name: "Focus", color: TrainingType::COLORS.last)
    april = activity!("Taille douce", type: registry, starts_on: Date.new(2027, 4, 10))
    april.update!(ends_on: Date.new(2027, 4, 10))
    mars = activity!("Greffe en mars", type: registry, starts_on: Date.new(2027, 3, 6))
    mars.update!(ends_on: Date.new(2027, 3, 6))
    activity!("Greffe sans date", type: registry)
    may = activity!("Focus de mai", type: focus, starts_on: Date.new(2027, 5, 3))
    may.update!(ends_on: Date.new(2027, 5, 7))
    activity!("Activité libre", type: nil)

    r = read("remplissage")
    assert_equal [ "Focus", "Greffe", nil ], r["groups"].map { |g| g.dig("type", "name") }
    assert_equal [ "Greffe en mars", "Taille douce", "Greffe sans date" ], r["groups"][1]["rows"].map { |l| l["name"] }
    assert_equal 3, r["groups"][1]["activities"]
    assert_equal "3 – 7 mai 2027", r["groups"][0]["rows"].sole["dates"]
  end

  test "remplissage : sans dates déclarées, la période et le lieu viennent des séances, une séance annulée est ignorée" do
    focus = activity!("Focus repris")
    class_session!(focus, Time.zone.local(2025, 3, 3, 9))
    last = class_session!(focus, Time.zone.local(2025, 3, 7, 9))
    last.update!(location: "Les 4 Sources")
    cancelled = class_session!(focus, Time.zone.local(2025, 4, 1, 9))
    cancelled.update!(cancelled_at: Time.current)

    row = read("remplissage")["groups"].flat_map { |g| g["rows"] }.sole
    assert_equal [ "2025-03-03", "2025-03-07" ], row.values_at("from", "until")
    assert_equal "3 – 7 mars 2025", row["dates"]
    assert_equal "Les 4 Sources", row["location"]
  end

  test "remplissage : les dates déclarées de l'activité priment sur celles des séances" do
    focus = activity!("Focus déclaré", starts_on: Date.new(2027, 5, 3))
    focus.update!(ends_on: Date.new(2027, 5, 7))
    class_session!(focus, Time.zone.local(2025, 3, 3, 9))

    row = read("remplissage")["groups"].flat_map { |g| g["rows"] }.sole
    assert_equal [ "2027-05-03", "2027-05-07" ], row.values_at("from", "until")
    assert_equal "3 – 7 mai 2027", row["dates"]
  end

  test "remplissage : une activité de démonstration ne se compte pas, une annulée reste marquée" do
    activity!("Démo").update!(demo: true)
    activity!("Annulée", status: "cancelled")
    r = read("remplissage")
    assert_equal [ "Annulée" ], r["groups"].flat_map { |g| g["rows"] }.map { |l| l["name"] }
    assert r["groups"].first["rows"].first["canceled"]
  end

  test "remplissage : une session fermée dont je ne suis pas membre ne se compte pas (simple membre)" do
    closed = Project.create!(hub: @hub, name: "Session fermée", kind: "academy", registration_mode: "closed",
                             creator: users(:two), access: "invite_only")
    closed.project_memberships.create!(user: users(:two))
    memberships(:one_wallonie).update_column(:role, "member")
    r = read("remplissage")
    assert_not_includes response.body, "Session fermée"
    assert_equal 0, r.dig("totals", "activities")
  end

  # ── Garde et isolation ────────────────────────────────────────────────────

  test "sans le grant academio dans ce hub : 403 sur les deux écrans, rien ne sort" do
    activity!("Taille d'hiver")
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @me, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @me }
    %w[finances occupancy].each do |what|
      get "/api/v1/my/academy/reporting/#{what}"
      assert_response :forbidden
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
      assert_not_includes response.body, "Taille d'hiver"
    end
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    delete session_path
    %w[finances occupancy].each do |what|
      get "/api/v1/my/academy/reporting/#{what}", headers: auth_for(@me, %w[projecto])
      assert_response :forbidden
      get "/api/v1/my/academy/reporting/#{what}", headers: auth_for(@me, %w[projecto academio])
      assert_response :success
    end
  end

  test "isolation : rien d'un autre hub, ni dans les finances ni dans le remplissage" do
    other = hubs(:catalunya)
    Membership.find_or_create_by!(user: @me, hub: other) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @me, hub: other, interface: "academio") { |g| g.granted_by = @me }
    secret = Current.set(user: @me, hub: other) { activity!("Poda catalana", hub: other) }
    other.expenses.create!(name: "X", amount_excl_vat_euros: "999", vat_rate: "0", payment_type: "bank_transfer", project: secret)
    activity!("Taille d'hiver")

    assert_equal 0, read("finances").dig("totals", "expenses_cents")
    assert_not_includes response.body, "Poda catalana"
    assert_equal [ "Taille d'hiver" ], read("remplissage")["groups"].flat_map { |g| g["rows"] }.map { |l| l["name"] }
    assert_not_includes response.body, "Poda catalana"
  end
end
