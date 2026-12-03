require "test_helper"

# v2 : l'onglet Reporting de l'Academy (`GET /api/v1/my/academy/reporting/finances`
# et `/remplissage`), pour les écrans React `/app/academy/reporting/…`. Les mêmes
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

  def activite!(nom, hub: @hub, type: @type, places: nil, starts_on: nil, statut: "confirmed")
    projet = Project.create!(hub: hub, name: nom, kind: "academy", academy_status: statut, registration_mode: "open",
                             creator: @moi, training_type: (hub == @hub ? type : nil), max_participants: places.to_i,
                             starts_on: starts_on)
    projet.project_memberships.create!(user: @moi)
    projet
  end

  def liste(projet)
    projet.tools.find_by(kind: "participant_list")&.root_recording ||
      projet.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
  end

  def inscrire!(projet, prenom, statut: "registered", categorie: nil)
    contact = projet.hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Exemple",
                                          email: "#{prenom.downcase}#{SecureRandom.hex(2)}@exemple.org")
    Recording.compose!(bucket: projet, creator: @moi, parent: liste(projet),
                       recordable: Participant.new(contact: contact, status: statut, source: "manual", participant_category: categorie),
                       title: prenom).recordable
  end

  def seance!(projet, debut)
    calendrier = projet.tools.find_by(kind: "schedule")&.root_recording ||
                 projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
    Recording.compose!(bucket: projet, creator: @moi, parent: calendrier,
                       recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 2.hours), title: "Séance").recordable
  end

  def lire(quoi)
    get "/api/v1/my/academy/reporting/#{quoi}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_#{quoi}")
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  # ── Finances ──────────────────────────────────────────────────────────────

  test "finances : les montants sont ceux du service v1, au centime" do
    projet = activite!("Forêt comestible d'automne")
    pa = inscrire!(projet, "Lea")
    pa.payments.create!(amount_cents: 10_000, status: "paid", kind: "full")
    pa.payments.create!(amount_cents: 2_000, status: "pending", kind: "balance")
    @hub.expenses.create!(name: "Location salle", amount_excl_vat_euros: "40", vat_rate: "0",
                          payment_type: "bank_transfer", status: "paid", project: projet)
    @hub.revenues.create!(name: "Subside", amount_excl_vat_euros: "30", vat_rate: "0",
                          payment_method: "bank_transfer", status: "received", project: projet)

    f = lire("finances")
    v1 = Academio::FinancialReport.new(@hub)
    assert_equal v1.totals[:net_cents], f.dig("totaux", "solde_cents")
    assert_equal 9_000, f.dig("totaux", "solde_cents")
    assert_equal 13_000, f.dig("totaux", "recettes_cents")
    assert_equal 4_000, f.dig("totaux", "depenses_cents")
    assert_equal v1.money_status[:paid_cents], f.dig("statut", "encaisse_cents")
    assert f["argent_a_circule"]
    assert_not f["vide"]

    ligne = f["par_activite"].sole
    assert_equal({ "id" => projet.id, "nom" => "Forêt comestible d'automne", "type" => "Stage",
                   "inscriptions_cents" => 10_000, "en_attente_cents" => 2_000, "autres_recettes_cents" => 3_000,
                   "depenses_cents" => 4_000, "solde_cents" => 9_000, "pot_commun" => nil },
                 ligne.except("url"))
    assert_match %r{\A/}, ligne["url"]
    type = f["par_type"].sole
    assert_equal({ "id" => @type.id, "nom" => "Stage", "couleur" => "#EF4444" }, type["type"])
    assert_equal [ 1, 13_000, 4_000, 9_000 ], type.values_at("activites", "recettes_cents", "depenses_cents", "solde_cents")
  end

  test "finances : le pot commun d'une activité sous règle, estimé tant que le bilan est ouvert" do
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by!(canonical_key: "academy")
    @hub.contribution_rules.create!(pole: pole, rate_percent: 50, effective_from: Date.new(2026, 10, 8))
    projet = activite!("Taille d'hiver", starts_on: Date.new(2026, 11, 14))
    inscrire!(projet, "Ada").payments.create!(amount_cents: 60_000, status: "paid", kind: "full", paid_at: Time.zone.local(2026, 11, 1, 10))
    @hub.expenses.create!(name: "Formateur", amount_excl_vat_euros: "200", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 15), project: projet)

    f = lire("finances")
    assert_equal({ "verse_cents" => 0, "bilans_clotures" => 0, "estime_cents" => 20_000, "bilans_ouverts" => 1 }, f["pot_commun"])
    assert_equal({ "cents" => 20_000, "cloture" => false }, f["par_activite"].sole["pot_commun"])
  end

  test "finances : rien n'a circulé ni n'est dû, l'état vide sans tableaux de zéros" do
    activite!("Taille d'hiver")
    f = lire("finances")
    assert f["vide"]
    assert_not f["argent_a_circule"]
    assert_empty f["par_activite"]
    assert_empty f["par_type"]
    assert_equal "/administratio/expenses", f.dig("liens", "administratif_depenses")
  end

  test "finances : le reste à encaisser, quand rien n'est encore payé" do
    projet = activite!("Greffe")
    tarif = Recording.compose!(bucket: projet, creator: @moi, parent: liste(projet),
                               recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 35_000), title: "Plein tarif").recordable
    inscrire!(projet, "Bob", statut: "confirmed", categorie: tarif)
    f = lire("finances")
    v1 = Academio::FinancialReport.new(@hub)
    assert_not f["vide"]
    assert_not f["argent_a_circule"]
    assert_equal v1.totals[:outstanding_cents], f.dig("totaux", "reste_a_encaisser_cents")
    reste = f["reste_a_encaisser"].sole
    assert_equal projet.id, reste["id"]
    assert_equal v1.outstanding_rows.sole[:outstanding_cents], reste["reste_cents"]
    assert reste["reste_cents"].positive?
  end

  test "les onglets : Reporting et ses deux sous-onglets mènent à la v2" do
    f = lire("finances")
    reporting = f["onglets"].find { |o| o["cle"] == "reporting" }
    assert_equal [ "Reporting", "/app/academy/reporting/finances" ], reporting.values_at("libelle", "url")
    assert_equal [ [ "finances", "Finances", "/app/academy/reporting/finances" ], [ "filling", "Remplissage", "/app/academy/reporting/remplissage" ] ],
                 f["sous_onglets"].map { |o| o.values_at("cle", "libelle", "url") }
    assert_equal "/app/academy", f["onglets"].first["url"]
  end

  # ── Remplissage ───────────────────────────────────────────────────────────

  test "remplissage : inscrits, places, remplissage, séances et présence, comme la v1" do
    projet = activite!("Taille douce")
    cat = Recording.compose!(bucket: projet, creator: @moi, parent: liste(projet),
                             recordable: ParticipantCategory.new(label: "Standard", quota: 10), title: "Standard").recordable
    alice = inscrire!(projet, "Alice", categorie: cat)
    bob = inscrire!(projet, "Bob", statut: "confirmed", categorie: cat)
    inscrire!(projet, "Carl", statut: "cancelled")
    s1 = seance!(projet, 3.days.ago.change(hour: 10))
    s2 = seance!(projet, 2.days.ago.change(hour: 10))
    Attendance.create!(schedule_entry: s1, participant: alice, present: true)
    Attendance.create!(schedule_entry: s2, participant: alice, present: true)
    Attendance.create!(schedule_entry: s1, participant: bob, present: true)
    Attendance.create!(schedule_entry: s2, participant: bob, present: false)
    sans_type = activite!("Atelier libre", type: nil, places: 5)

    r = lire("remplissage")
    assert_equal({ "activites" => 2, "inscrits" => 2, "remplissage" => 2.0 / 15, "presence" => 0.75 }, r["totaux"])
    assert_equal [ "Stage", nil ], r["groupes"].map { |g| g.dig("type", "nom") }
    groupe = r["groupes"].first
    assert_equal [ 1, 2, 10, 0.2 ], groupe.values_at("activites", "inscrits", "places", "remplissage")
    ligne = groupe["lignes"].sole
    assert_equal [ projet.id, 2, 10, 0.2, 2, 0.75, false, 0 ],
                 ligne.values_at("id", "inscrits", "places", "remplissage", "seances", "presence", "annulee", "en_attente_acompte")
    assert_equal 3.days.ago.to_date.iso8601, ligne["du"]
    assert ligne["dates"].present?
    vide = r["groupes"].last["lignes"].sole
    assert_equal [ sans_type.id, 0, 5, 0.0, 0, nil ], vide.values_at("id", "inscrits", "places", "remplissage", "seances", "presence")
    assert_nil vide["dates"]
    assert_equal "/app/academy/reporting/finances", r.dig("liens", "finances")
  end

  test "remplissage : une activité de démonstration ne se compte pas, une annulée reste marquée" do
    activite!("Démo").update!(demo: true)
    activite!("Annulée", statut: "cancelled")
    r = lire("remplissage")
    assert_equal [ "Annulée" ], r["groupes"].flat_map { |g| g["lignes"] }.map { |l| l["nom"] }
    assert r["groupes"].first["lignes"].first["annulee"]
  end

  test "remplissage : une session fermée dont je ne suis pas membre ne se compte pas (simple membre)" do
    fermee = Project.create!(hub: @hub, name: "Session fermée", kind: "academy", registration_mode: "closed",
                             creator: users(:two), access: "invite_only")
    fermee.project_memberships.create!(user: users(:two))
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
    %w[finances remplissage].each do |quoi|
      get "/api/v1/my/academy/reporting/#{quoi}"
      assert_response :forbidden
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
      assert_not_includes response.body, "Taille d'hiver"
    end
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    delete session_path
    %w[finances remplissage].each do |quoi|
      get "/api/v1/my/academy/reporting/#{quoi}", headers: auth_for(@moi, %w[projecto])
      assert_response :forbidden
      get "/api/v1/my/academy/reporting/#{quoi}", headers: auth_for(@moi, %w[projecto academio])
      assert_response :success
    end
  end

  test "isolation : rien d'un autre hub, ni dans les finances ni dans le remplissage" do
    autre = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: autre) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @moi, hub: autre, interface: "academio") { |g| g.granted_by = @moi }
    secret = Current.set(user: @moi, hub: autre) { activite!("Poda catalana", hub: autre) }
    autre.expenses.create!(name: "X", amount_excl_vat_euros: "999", vat_rate: "0", payment_type: "bank_transfer", project: secret)
    activite!("Taille d'hiver")

    assert_equal 0, lire("finances").dig("totaux", "depenses_cents")
    assert_not_includes response.body, "Poda catalana"
    assert_equal [ "Taille d'hiver" ], lire("remplissage")["groupes"].flat_map { |g| g["lignes"] }.map { |l| l["nom"] }
    assert_not_includes response.body, "Poda catalana"
  end
end
