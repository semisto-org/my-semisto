require "test_helper"

# v2 : l'onglet Reporting de l'Academy (`GET /api/v1/my/academy/reporting/finances`
# et `/occupancy`), pour les écrans React `/app/academy/reporting/…`. Les mêmes
# services que les écrans v1 `/academio/finances` et `/academio/reporting`, la
# même garde (le grant `academio` dans le hub courant), rien d'un autre hub.
class ApiMyAcademyReportingTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @type = @hub.training_types.create!(name: "Stage", color: "#EF4444")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def activite!(name, hub: @hub, type: @type, places: nil, starts_on: nil, statut: "confirmed")
    project = Project.create!(hub: hub, name: name, kind: "academy", academy_status: statut, registration_mode: "open",
                             creator: @moi, training_type: (hub == @hub ? type : nil), max_participants: places.to_i,
                             starts_on: starts_on)
    project.project_memberships.create!(user: @moi)
    project
  end

  def liste(project)
    project.tools.find_by(kind: "participant_list")&.root_recording ||
      project.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
  end

  def inscrire!(project, first_name, statut: "registered", categorie: nil)
    contact = project.hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple",
                                          email: "#{first_name.downcase}#{SecureRandom.hex(2)}@exemple.org")
    Recording.compose!(bucket: project, creator: @moi, parent: liste(project),
                       recordable: Participant.new(contact: contact, status: statut, source: "manual", participant_category: categorie),
                       title: first_name).recordable
  end

  def tarif!(project, first_name, price)
    category = Recording.compose!(bucket: project, creator: @moi, parent: liste(project),
                                   recordable: ParticipantCategory.new(label: "Adulte #{first_name}", price_cents: price)).recordable
    inscrire!(project, first_name, categorie: category)
  end

  def seance!(project, start)
    calendar = project.tools.find_by(kind: "schedule")&.root_recording ||
                 project.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
    Recording.compose!(bucket: project, creator: @moi, parent: calendar,
                       recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 2.hours), title: "Séance").recordable
  end

  def lire(what)
    get "/api/v1/my/academy/reporting/#{what == "remplissage" ? "occupancy" : what}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_#{what}")
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  # ── Finances ──────────────────────────────────────────────────────────────

  test "finances : les montants sont ceux du service v1, au centime" do
    project = activite!("Forêt comestible d'automne")
    pa = inscrire!(project, "Lea")
    pa.payments.create!(amount_cents: 10_000, status: "paid", kind: "full")
    pa.payments.create!(amount_cents: 2_000, status: "pending", kind: "balance")
    @hub.expenses.create!(name: "Location salle", amount_excl_vat_euros: "40", vat_rate: "0",
                          payment_type: "bank_transfer", status: "paid", project: project)
    @hub.revenues.create!(name: "Subside", amount_excl_vat_euros: "30", vat_rate: "0",
                          payment_method: "bank_transfer", status: "received", project: project)

    f = lire("finances")
    v1 = Academio::FinancialReport.new(@hub)
    assert_equal v1.totals[:net_cents], f.dig("totaux", "solde_cents")
    assert_equal 9_000, f.dig("totaux", "solde_cents")
    assert_equal 13_000, f.dig("totaux", "recettes_cents")
    assert_equal 4_000, f.dig("totaux", "depenses_cents")
    assert_equal v1.money_status[:paid_cents], f.dig("statut", "encaisse_cents")
    assert f["argent_a_circule"]
    assert_not f["vide"]

    row = f["par_activite"].sole
    assert_equal({ "id" => project.id, "nom" => "Forêt comestible d'automne", "type" => "Stage",
                   "inscriptions_cents" => 10_000, "en_attente_cents" => 2_000, "autres_recettes_cents" => 3_000,
                   "depenses_cents" => 4_000, "solde_cents" => 9_000, "pot_commun" => nil,
                   "season" => nil, "finished" => false, "shared_cents" => 0, "available_cents" => 9_000 },
                 row.except("url"))
    assert_match %r{\A/}, row["url"]
    type = f["par_type"].sole
    assert_equal({ "id" => @type.id, "nom" => "Stage", "couleur" => "#EF4444" }, type["type"])
    assert_equal [ 1, 13_000, 4_000, 9_000 ], type.values_at("activites", "recettes_cents", "depenses_cents", "solde_cents")
  end

  test "finances : le pot commun d'une activité sous règle, estimé tant que le bilan est ouvert" do
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by!(canonical_key: "academy")
    @hub.contribution_rules.create!(pole: pole, rate_percent: 50, effective_from: Date.new(2026, 10, 8))
    project = activite!("Taille d'hiver", starts_on: Date.new(2026, 11, 14))
    inscrire!(project, "Ada").payments.create!(amount_cents: 60_000, status: "paid", kind: "full", paid_at: Time.zone.local(2026, 11, 1, 10))
    @hub.expenses.create!(name: "Formateur", amount_excl_vat_euros: "200", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 15), project: project)

    f = lire("finances")
    assert_equal({ "verse_cents" => 0, "bilans_clotures" => 0, "estime_cents" => 20_000, "bilans_ouverts" => 1 }, f["pot_commun"])
    assert_equal({ "cents" => 20_000, "cloture" => false }, f["par_activite"].sole["pot_commun"])
  end

  test "finances: what each season leaves to pay a coordinator" do
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by!(canonical_key: "academy")
    @hub.contribution_rules.create!(pole: pole, rate_percent: 50, effective_from: Date.new(2026, 10, 8))
    paid = lambda do |project, first_name, cents|
      inscrire!(project, first_name).payments.create!(amount_cents: cents, status: "paid", kind: "full")
      project
    end
    spent = lambda do |name, euros, **owner|
      @hub.expenses.create!(name: name, amount_excl_vat_euros: euros, vat_rate: "0", payment_type: "bank_transfer", status: "paid", **owner)
    end
    travel_to Time.zone.local(2026, 12, 30, 12) do
      long_course = paid.(activite!("Cursus", starts_on: Date.new(2025, 9, 20)), "Ada", 100_000)
      long_course.update!(ends_on: Date.new(2026, 6, 20))
      spent.("Formateur", "300", project: long_course)
      # Its last day is in August: same season; the next day opens another one.
      paid.(activite!("Greffe", starts_on: Date.new(2026, 8, 31)), "Bob", 5_000)
      paid.(activite!("Taille", starts_on: Date.new(2026, 11, 14)), "Eve", 20_000)
      paid.(activite!("Focus mars", starts_on: Date.new(2027, 3, 1)), "Zoe", 40_000)
      # The coordinator's own pay, on the pole and on no activity: never deducted.
      spent.("Prestations de coordination", "900", pole: pole)

      seasons = lire("finances")["seasons"]
      assert_equal [ [ 2026, "2026-2027", false, false ], [ 2025, "2025-2026", true, true ] ],
                   seasons.map { |s| s.values_at("year", "label", "over", "default") }
      current, last = seasons
      assert_equal({ "activities" => 2, "revenue_cents" => 105_000, "expenses_cents" => 30_000, "shared_cents" => 0, "available_cents" => 75_000 }, last["finished"])
      assert_equal 0, last.dig("upcoming", "activities")
      # Under the common pot rule, half is left; the March session is not earned yet.
      assert_equal({ "activities" => 1, "revenue_cents" => 20_000, "expenses_cents" => 0, "shared_cents" => 10_000, "available_cents" => 10_000 }, current["finished"])
      assert_equal [ 1, 40_000 ], current["upcoming"].values_at("activities", "revenue_cents")
      assert_equal [ [ "Stage", 75_000 ] ], last["by_type"].map { |t| [ t.dig("type", "nom"), t["available_cents"] ] }
    end
  end

  test "finances : rien n'a circulé ni n'est dû, l'état vide sans tableaux de zéros" do
    activite!("Taille d'hiver")
    f = lire("finances")
    assert f["vide"]
    assert_not f["argent_a_circule"]
    assert_empty f["par_activite"]
    assert_empty f["par_type"]
    assert_equal "/app/administration/expenses", f.dig("liens", "administratif_depenses")
  end

  test "finances : le reste à encaisser, quand rien n'est encore payé" do
    project = activite!("Greffe")
    rate = Recording.compose!(bucket: project, creator: @moi, parent: liste(project),
                               recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 35_000), title: "Plein tarif").recordable
    inscrire!(project, "Bob", statut: "confirmed", categorie: rate)
    f = lire("finances")
    v1 = Academio::FinancialReport.new(@hub)
    assert_not f["vide"]
    assert_not f["argent_a_circule"]
    assert_equal v1.totals[:outstanding_cents], f.dig("totaux", "reste_a_encaisser_cents")
    remainder = f["reste_a_encaisser"].sole
    assert_equal project.id, remainder["id"]
    assert_equal v1.outstanding_rows.sole[:outstanding_cents], remainder["reste_cents"]
    assert remainder["reste_cents"].positive?
  end

  test "finances : encaissé, attendu et en retard en tête, le retard par activité, la plus en retard d'abord" do
    # Session à venir : un acompte payé (attendu = le solde), un acompte absent depuis 3 jours (en retard).
    future = activite!("Focus novembre", starts_on: 20.days.from_now.to_date)
    future.update!(ends_on: future.starts_on)
    tarif!(future, "Anne", 9000).payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    travel_to(3.days.ago) { tarif!(future, "Paul", 9000) }
    # Une inscription de l'heure : sa place est encore tenue, son acompte pas encore en retard.
    tarif!(future, "Sofia", 9000)
    # Session commencée : le solde restant est en retard.
    past = activite!("Taille octobre", starts_on: 2.days.ago.to_date)
    past.update!(ends_on: past.starts_on)
    tarif!(past, "Lucas", 5000).payments.create!(amount_cents: 2000, status: "paid", kind: "deposit")

    f = lire("finances")
    assert_equal 5_000, f.dig("statut", "encaisse_cents")
    assert_equal 15_000, f.dig("statut", "attendu_cents"), "60 € (solde d'Anne) + 90 € (Sofia, place encore tenue)"
    assert_equal 12_000, f.dig("statut", "en_retard_cents"), "90 € (acompte de Paul) + 30 € (solde de Lucas)"
    assert_equal 2, f.dig("statut", "en_retard_personnes")
    overdue = f["reste_a_encaisser"].select { |r| r["en_retard_cents"].positive? }
    assert_equal 2, overdue.size
    assert_equal future.id, f["reste_a_encaisser"].first["id"], "la session au plus gros retard vient en tête"
    v1 = Academio::FinancialReport.new(@hub).money_status
    assert_equal [ v1[:upcoming_cents], v1[:late_cents], v1[:late_count] ],
                 f["statut"].values_at("attendu_cents", "en_retard_cents", "en_retard_personnes")
  end

  test "finances : rien en retard, le bloc statut est à zéro" do
    future = activite!("Focus novembre", starts_on: 20.days.from_now.to_date)
    tarif!(future, "Anne", 9000).payments.create!(amount_cents: 9000, status: "paid", kind: "full")

    f = lire("finances")
    assert_equal [ 0, 0 ], f["statut"].values_at("en_retard_cents", "en_retard_personnes")
    assert_empty f["reste_a_encaisser"]
  end

  test "finances : une session annulée n'attend rien et n'est jamais en retard" do
    cancelled = activite!("Cursus annulé", starts_on: 5.days.ago.to_date)
    cancelled.update!(ends_on: cancelled.starts_on)
    tarif!(cancelled, "Anne", 360_000).payments.create!(amount_cents: 35_000, status: "refunded", kind: "deposit", refunded_at: Time.current)
    tarif!(cancelled, "Paul", 360_000)
    cancelled.update!(academy_status: "cancelled")

    f = lire("finances")
    assert_equal [ 0, 0, 0 ], f["statut"].values_at("attendu_cents", "en_retard_cents", "en_retard_personnes")
    assert_equal 0, f.dig("totaux", "attendu_cents")
    assert_empty f["reste_a_encaisser"]
  end

  # 250 (Alice) + 150 (Bob) + 300 (pack d'Alice) = 700 € attendus ; Carl (annulé) et son pack sont exclus.
  def activite_avec_packs!
    project = activite!("Formation packs")
    full = Recording.compose!(bucket: project, creator: @moi, parent: liste(project),
                               recordable: ParticipantCategory.new(label: "Plein", price_cents: 25_000), title: "Plein").recordable
    reduced = Recording.compose!(bucket: project, creator: @moi, parent: liste(project),
                                recordable: ParticipantCategory.new(label: "Réduit", price_cents: 15_000), title: "Réduit").recordable
    alice = inscrire!(project, "Alice", categorie: full)
    inscrire!(project, "Bob", statut: "confirmed", categorie: reduced)
    carl = inscrire!(project, "Carl", statut: "cancelled", categorie: full)
    pack = Recording.compose!(bucket: project, creator: @moi, parent: liste(project),
                              recordable: TrainingPack.new(name: "Pack duo", price_cents: 30_000), title: "Pack duo").recordable
    alice.registration_packs.create!(training_pack: pack)
    carl.registration_packs.create!(training_pack: pack)
    [ project, alice ]
  end

  test "finances : l'attendu est le tarif des inscrits plus les packs, les annulés exclus" do
    project, = activite_avec_packs!

    f = lire("finances")
    assert_equal 70_000, f.dig("totaux", "attendu_cents")
    assert_equal 70_000, f.dig("totaux", "reste_a_encaisser_cents"), "rien d'encaissé : tout reste à encaisser"
    remainder = f["reste_a_encaisser"].sole
    assert_equal [ project.id, 70_000, 0, 70_000 ], remainder.values_at("id", "attendu_cents", "encaisse_cents", "reste_cents")
    assert_not f["argent_a_circule"], "un reste à encaisser n'exhume pas les tableaux de zéros"
    assert_empty f["par_activite"]
    assert_empty f["par_type"]
  end

  test "finances : ce qui est encaissé sort du reste à encaisser" do
    _project, alice = activite_avec_packs!
    Payment.create!(participant: alice, amount_cents: 25_000, status: "paid")

    f = lire("finances")
    assert_equal 45_000, f.dig("totaux", "reste_a_encaisser_cents")
    assert_equal 45_000, f["reste_a_encaisser"].sole["reste_cents"]
  end

  test "finances : les recettes d'un autre hub n'entrent pas dans l'attendu" do
    activite_avec_packs!
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Autre", kind: "academy", creator: @moi)
    root = elsewhere.install_tool!(kind: "participant_list", name: "P", creator: @moi).root_recording
    category = Recording.compose!(bucket: elsewhere, creator: @moi, parent: root,
                                   recordable: ParticipantCategory.new(label: "X", price_cents: 99_900), title: "X").recordable
    contact = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Z", email: "z-fin@exemple.org")
    Recording.compose!(bucket: elsewhere, creator: @moi, parent: root,
                       recordable: Participant.new(contact: contact, participant_category: category, status: "registered", source: "manual"), title: "Z")

    f = lire("finances")
    assert_equal 70_000, f.dig("totaux", "reste_a_encaisser_cents"), "les 999 € de l'autre hub n'apparaissent pas"
    assert_equal 1, f["reste_a_encaisser"].size
  end

  test "les onglets : Reporting et ses sous-onglets mènent à la v2" do
    f = lire("finances")
    reporting = f["onglets"].find { |o| o["cle"] == "reporting" }
    assert_equal [ "Reporting", "/app/academy/reporting/finances" ], reporting.values_at("libelle", "url")
    assert_equal [ [ "finances", "Finances", "/app/academy/reporting/finances" ], [ "filling", "Remplissage", "/app/academy/reporting/occupancy" ],
                   [ "channels", "Canaux", "/app/academy/reporting/channels" ] ],
                 f["sous_onglets"].map { |o| o.values_at("cle", "libelle", "url") }
    assert_equal "/app/academy", f["onglets"].first["url"]
  end

  # ── Remplissage ───────────────────────────────────────────────────────────

  test "remplissage : inscrits, places, remplissage, séances et présence, comme la v1" do
    project = activite!("Taille douce")
    cat = Recording.compose!(bucket: project, creator: @moi, parent: liste(project),
                             recordable: ParticipantCategory.new(label: "Standard", quota: 10), title: "Standard").recordable
    alice = inscrire!(project, "Alice", categorie: cat)
    bob = inscrire!(project, "Bob", statut: "confirmed", categorie: cat)
    inscrire!(project, "Carl", statut: "cancelled")
    s1 = seance!(project, 3.days.ago.change(hour: 10))
    s2 = seance!(project, 2.days.ago.change(hour: 10))
    Attendance.create!(schedule_entry: s1, participant: alice, present: true)
    Attendance.create!(schedule_entry: s2, participant: alice, present: true)
    Attendance.create!(schedule_entry: s1, participant: bob, present: true)
    Attendance.create!(schedule_entry: s2, participant: bob, present: false)
    without_type = activite!("Atelier libre", type: nil, places: 5)

    r = lire("remplissage")
    assert_equal({ "activites" => 2, "inscrits" => 2, "remplissage" => 2.0 / 15, "presence" => 0.75 }, r["totaux"])
    assert_equal [ "Stage", nil ], r["groupes"].map { |g| g.dig("type", "nom") }
    group = r["groupes"].first
    assert_equal [ 1, 2, 10, 0.2 ], group.values_at("activites", "inscrits", "places", "remplissage")
    row = group["lignes"].sole
    assert_equal [ project.id, 2, 10, 0.2, 2, 0.75, false, 0 ],
                 row.values_at("id", "inscrits", "places", "remplissage", "seances", "presence", "annulee", "en_attente_acompte")
    assert_equal 3.days.ago.to_date.iso8601, row["du"]
    assert row["dates"].present?
    empty = r["groupes"].last["lignes"].sole
    assert_equal [ without_type.id, 0, 5, 0.0, 0, nil ], empty.values_at("id", "inscrits", "places", "remplissage", "seances", "presence")
    assert_nil empty["dates"]
    assert_equal "/app/academy/reporting/finances", r.dig("liens", "finances")
  end

  # La présence se divisait par TOUTES les séances, futures comprises : « 0 % » n'était
  # pas une mesure mais un artefact de division. Sans séance évaluable : null, jamais 0.
  test "remplissage : aucune séance n'a eu lieu, la présence est nulle (jamais 0)" do
    future = activite!("Formation à venir")
    cat = Recording.compose!(bucket: future, creator: @moi, parent: liste(future),
                             recordable: ParticipantCategory.new(label: "Standard", quota: 10), title: "Standard").recordable
    inscrire!(future, "Dalia", categorie: cat)
    seance!(future, 20.days.from_now.change(hour: 9))

    r = lire("remplissage")
    row = r["groupes"].flat_map { |g| g["lignes"] }.sole
    assert_equal 1, row["seances"]
    assert_nil row["presence"], "aucune séance évaluable : pas de pourcentage de présence"
    assert_equal 0.1, row["remplissage"]
    assert_nil r.dig("totaux", "presence")
  end

  test "remplissage : sans quota, le remplissage est nul, jamais une division par zéro" do
    without = activite!("Sans quota")
    inscrire!(without, "Zoé")

    r = lire("remplissage")
    row = r["groupes"].flat_map { |g| g["lignes"] }.sole
    assert_equal [ 1, 0 ], row.values_at("inscrits", "places")
    assert_nil row["remplissage"]
    assert_nil r["groupes"].first["remplissage"]
    assert_nil r.dig("totaux", "remplissage")
  end

  test "remplissage : groupes par type (ordre alphabétique, sans type en dernier), puis par date (sans date en fin de groupe)" do
    registry = @hub.training_types.create!(name: "Greffe", color: TrainingType::COLORS.first)
    focus = @hub.training_types.create!(name: "Focus", color: TrainingType::COLORS.last)
    april = activite!("Taille douce", type: registry, starts_on: Date.new(2027, 4, 10))
    april.update!(ends_on: Date.new(2027, 4, 10))
    mars = activite!("Greffe en mars", type: registry, starts_on: Date.new(2027, 3, 6))
    mars.update!(ends_on: Date.new(2027, 3, 6))
    activite!("Greffe sans date", type: registry)
    may = activite!("Focus de mai", type: focus, starts_on: Date.new(2027, 5, 3))
    may.update!(ends_on: Date.new(2027, 5, 7))
    activite!("Activité libre", type: nil)

    r = lire("remplissage")
    assert_equal [ "Focus", "Greffe", nil ], r["groupes"].map { |g| g.dig("type", "nom") }
    assert_equal [ "Greffe en mars", "Taille douce", "Greffe sans date" ], r["groupes"][1]["lignes"].map { |l| l["nom"] }
    assert_equal 3, r["groupes"][1]["activites"]
    assert_equal "3 – 7 mai 2027", r["groupes"][0]["lignes"].sole["dates"]
  end

  test "remplissage : sans dates déclarées, la période et le lieu viennent des séances, une séance annulée est ignorée" do
    focus = activite!("Focus repris")
    seance!(focus, Time.zone.local(2025, 3, 3, 9))
    last = seance!(focus, Time.zone.local(2025, 3, 7, 9))
    last.update!(location: "Les 4 Sources")
    cancelled = seance!(focus, Time.zone.local(2025, 4, 1, 9))
    cancelled.update!(cancelled_at: Time.current)

    row = lire("remplissage")["groupes"].flat_map { |g| g["lignes"] }.sole
    assert_equal [ "2025-03-03", "2025-03-07" ], row.values_at("du", "au")
    assert_equal "3 – 7 mars 2025", row["dates"]
    assert_equal "Les 4 Sources", row["lieu"]
  end

  test "remplissage : les dates déclarées de l'activité priment sur celles des séances" do
    focus = activite!("Focus déclaré", starts_on: Date.new(2027, 5, 3))
    focus.update!(ends_on: Date.new(2027, 5, 7))
    seance!(focus, Time.zone.local(2025, 3, 3, 9))

    row = lire("remplissage")["groupes"].flat_map { |g| g["lignes"] }.sole
    assert_equal [ "2027-05-03", "2027-05-07" ], row.values_at("du", "au")
    assert_equal "3 – 7 mai 2027", row["dates"]
  end

  test "remplissage : une activité de démonstration ne se compte pas, une annulée reste marquée" do
    activite!("Démo").update!(demo: true)
    activite!("Annulée", statut: "cancelled")
    r = lire("remplissage")
    assert_equal [ "Annulée" ], r["groupes"].flat_map { |g| g["lignes"] }.map { |l| l["nom"] }
    assert r["groupes"].first["lignes"].first["annulee"]
  end

  test "remplissage : une session fermée dont je ne suis pas membre ne se compte pas (simple membre)" do
    closed = Project.create!(hub: @hub, name: "Session fermée", kind: "academy", registration_mode: "closed",
                             creator: users(:two), access: "invite_only")
    closed.project_memberships.create!(user: users(:two))
    memberships(:one_wallonie).update_column(:role, "member")
    r = lire("remplissage")
    assert_not_includes response.body, "Session fermée"
    assert_equal 0, r.dig("totaux", "activites")
  end

  # ── Garde et isolation ────────────────────────────────────────────────────

  test "sans le grant academio dans ce hub : 403 sur les deux écrans, rien ne sort" do
    activite!("Taille d'hiver")
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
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
      get "/api/v1/my/academy/reporting/#{what}", headers: auth_for(@moi, %w[projecto])
      assert_response :forbidden
      get "/api/v1/my/academy/reporting/#{what}", headers: auth_for(@moi, %w[projecto academio])
      assert_response :success
    end
  end

  test "isolation : rien d'un autre hub, ni dans les finances ni dans le remplissage" do
    other = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: other) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @moi, hub: other, interface: "academio") { |g| g.granted_by = @moi }
    secret = Current.set(user: @moi, hub: other) { activite!("Poda catalana", hub: other) }
    other.expenses.create!(name: "X", amount_excl_vat_euros: "999", vat_rate: "0", payment_type: "bank_transfer", project: secret)
    activite!("Taille d'hiver")

    assert_equal 0, lire("finances").dig("totaux", "depenses_cents")
    assert_not_includes response.body, "Poda catalana"
    assert_equal [ "Taille d'hiver" ], lire("remplissage")["groupes"].flat_map { |g| g["lignes"] }.map { |l| l["nom"] }
    assert_not_includes response.body, "Poda catalana"
  end
end
