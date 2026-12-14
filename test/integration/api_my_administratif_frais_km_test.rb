require "test_helper"

# v2 (A12) : les Frais kilométriques d'Administratif
# (`GET /api/v1/my/administratif/frais-km`). Les notes que la personne voit
# (un admin tout le hub, un membre les siennes), l'exercice choisi par
# l'écran, les onglets, les colonnes et les totaux ; la même garde que la v1.
# Et la saisie stricte des kilomètres et du tarif, partagée par l'écran v1,
# l'API et l'écran v2.
class ApiMyAdministratifFraisKmTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administratif/frais-km".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @member = users(:two) # simple membre de wallonie
    connecter(@admin)
  end

  teardown { Administratio::FraisKmVue.plafond = Administratio::FraisKmVue::PLAFOND }

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: user, interface: "administratio", hub: @hub)
  end

  def note(km: 100, user: @member, period: "01-03/2026", journey: "Ciney vers Namur", created_at: Time.zone.local(2026, 3, 31, 12))
    @hub.mileage_claims.create!(user: user, kilometers: km, period: period, journey: journey, created_at: created_at)
  end

  def lire(params = {})
    get URL, params: params
    assert_response :success
    JSON.parse(response.body)["administratif_frais_km"]
  end

  test "sans le grant administratio : 403" do
    InterfaceGrant.where(user: @admin, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
  end

  test "le tableau : onglets de l'exercice, colonnes, totaux du pied, coquille" do
    a = note(km: 100)
    b = note(km: 50.5, journey: "Ciney vers Namur\nNamur vers Ciney")
    b.approve!(by: @admin)
    note(km: 10, created_at: Time.zone.local(2025, 12, 31, 12))

    l = lire(exercice: 2026)
    assert_equal [ 2, false ], l.values_at("total", "tronque")
    assert_equal({ "amount" => 6_321, "kilometers" => 150.5 }, l["totaux"])
    assert_equal [ [ nil, 2 ], [ "submitted", 1 ], [ "approved", 1 ], [ "paid", 0 ], [ "rejected", 0 ] ], l["onglets"].map { _1.values_at("cle", "nombre") }
    assert_equal "mileage_claims", l.dig("colonnes", "table")
    assert_equal "Tarif par km", l.dig("colonnes", "libelles", "rate")
    assert l["admin"]
    premiere = l["lignes"].find { _1["id"] == a.id }
    assert_equal [ "KM-#{a.sequence_number}", 100, 42, 4_200, "submitted", "À valider", %w[period journey kilometers] ],
                 [ premiere["reference"], premiere["kilometers"], premiere["rate_cents"], premiere["amount_cents"], *premiere["status"].values_at("cle", "libelle"), premiere["edit_fields"] ]
    # Un trajet sur plusieurs lignes se corrige dans la fiche, pas dans sa cellule.
    assert_equal %w[period kilometers], l["lignes"].find { _1["id"] == b.id }["edit_fields"]

    assert_equal [ a.id ], lire(exercice: 2026, status: "submitted")["lignes"].map { _1["id"] }
    assert_equal 3, lire(exercice: "tous")["total"]
    entree = l.dig("barre", "groupes").flat_map { _1["entrees"] }.find { _1["cle"] == "mileage_claims" }
    assert_match %r{\A/app/administratif/frais-km\?}, entree["url"]
  end

  # Reprise Notion (2026-10-20) : une note historique d'une personne sans compte, aux km décimaux, garde son
  # demandeur externe et le détail de ses trajets (règle portée du banc système v1).
  test "une note reprise de Notion montre le demandeur externe, les km décimaux et les trajets, en liste comme en fiche" do
    historique = @hub.mileage_claims.create!(
      sequence_number: 23, external_requester_name: "Camille Exemple", kilometers: BigDecimal("95.5"), rate_cents: 42,
      period: "11/2024 à 03/2025", status: "paid", paid_on: Date.new(2025, 4, 23),
      journey: "- 15.03.2025 Formation taille 30 km\n- 19.03.2025 Formation greffe 65,5 km\n\nRéf. Tally : tAlLy01"
    )
    ligne = lire(exercice: "tous")["lignes"].find { _1["id"] == historique.id }
    assert_equal [ "Camille Exemple", 95.5, 4_011 ], ligne.values_at("requester", "kilometers", "amount_cents")
    get "/api/v1/administratio/mileage_claims/#{historique.id}"
    fiche = response.parsed_body["mileage_claim"]
    assert_equal [ "Camille Exemple", 4_011 ], fiche.values_at("requester_display_name", "amount_cents")
    assert_includes fiche["journey"], "Formation greffe 65,5 km"
  end

  test "un membre ne voit que ses notes, et ne corrige plus une note décidée" do
    a_moi = note(km: 20, user: @member)
    a_moi.approve!(by: @admin)
    note(km: 30, user: @admin)
    connecter(@member)
    l = lire(exercice: 2026)
    assert_equal [ a_moi.id ], l["lignes"].map { _1["id"] }
    assert_equal [ false, [] ], [ l["admin"], l["lignes"].sole["edit_fields"] ]
  end

  test "au-delà du plafond, la liste s'arrête et le dit ; les totaux portent sur tout le filtre" do
    3.times { note(km: 1) }
    Administratio::FraisKmVue.plafond = 2
    l = lire(exercice: 2026)
    assert_equal [ 3, 2, true, 2, 3 ], [ l["total"], l["plafond"], l["tronque"], l["lignes"].size, l.dig("totaux", "kilometers") ]
  end

  # Règle portée de la v1 (2026-11-01, Michael) : tableau « façon Airtable », plus de pagination, toutes les notes
  # du filtre, les plus anciennes comprises (sous le plafond de sécurité).
  test "toutes les notes s'affichent, sans pagination, la plus ancienne comprise" do
    ancienne = note(km: 1)
    ancienne.update_columns(created_at: 2.years.ago)
    Administratio::BaseController::PER_PAGE.times { note(km: 1) }
    l = lire(exercice: "tous")
    assert_equal [ Administratio::BaseController::PER_PAGE + 1, false ], [ l["lignes"].size, l["tronque"] ]
    assert_includes l["lignes"].map { _1["id"] }, ancienne.id
  end

  test "l'exercice propre d'une structure (non civil) borne la liste" do
    asbl = structures(:semisto_asbl)
    @hub.fiscal_years.create!(structure: asbl, starts_on: Date.new(2025, 7, 1), ends_on: Date.new(2026, 6, 30))
    dedans = note(km: 5, created_at: Time.zone.local(2026, 3, 1, 12))
    note(km: 6, created_at: Time.zone.local(2025, 3, 1, 12))
    assert_equal [ dedans.id ], lire(exercice: 2025, structure_id: asbl.id)["lignes"].map { _1["id"] }
  end

  test "corriger : kilomètres et tarif se lisent strictement, jamais arrondis ni mis à 0" do
    claim = note(km: 100)
    url = "/api/v1/administratio/mileage_claims/#{claim.id}"
    patch url, params: { kilometers: "95,5", rate_euros: "0,43" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    claim.reload
    assert_equal [ 95.5.to_d, 43, 4_107 ], [ claim.kilometers, claim.rate_cents, claim.amount_cents ]

    patch url, params: { kilometers: "1 234,5" }, as: :json, headers: MEME_ORIGINE
    assert_equal 1_234.5.to_d, claim.reload.kilometers

    # « 1.234 » n'est ni 1,2 km ni 1 234 km ; « 95,25 » a trop de décimales ; « douze » ne se lit pas.
    [ "1.234", "95,25", "douze", 95.25 ].each do |saisie|
      patch url, params: { kilometers: saisie }, as: :json, headers: MEME_ORIGINE
      assert_response :unprocessable_content, saisie.inspect
      assert_equal "invalid", response.parsed_body.dig("error", "code")
      assert_equal 1_234.5.to_d, claim.reload.kilometers, saisie.inspect
    end

    # Le barème fédéral à quatre décimales ne s'arrondit pas en silence : le stockage est en cents.
    patch url, params: { rate_euros: "0,4246" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_match(/tarif en euros/, response.parsed_body.dig("error", "messages").join)
    assert_equal 43, claim.reload.rate_cents

    # La cellule du tableau suit la même lecture.
    patch "#{url}/field", params: { field: "kilometers", value: "12,345" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal 1_234.5.to_d, claim.reload.kilometers
  end

  test "l'OpenAPI décrit l'écran" do
    get "/api/v1/openapi.json"
    paths = JSON.parse(response.body)["paths"]
    assert_match(/mileage claims/, paths.dig("/my/administratif/frais-km", "get", "summary"))
  end
end
