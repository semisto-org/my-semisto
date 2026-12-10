require "test_helper"

# v2 (A7) : la Caisse d'Administratif (`GET /api/v1/my/administratif/caisse`),
# jumelle de l'écran v1 `/administratio/cash` : une caisse par structure, le
# solde sur toutes les dates, les mouvements de l'exercice, le verrou
# d'exercice, et les saisies lues strictement (`MontantSaisi`) par
# `/administratio/transactions`. Rien d'un autre hub.
class ApiMyAdministratifCaisseTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administratif/caisse".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    @caisse = CashAccount.caisse_for(@hub, structure: @structure)
  end

  def mouvement(euros, direction, date: Date.new(2026, 3, 10), caisse: @caisse, **attrs)
    caisse.transactions.create!(date: date, amount_euros: euros, direction: direction, counterpart: "Exemple", **attrs)
  end

  def lire(params = {})
    get URL, params: params
    assert_response :success
    response.parsed_body["administratif_caisse"]
  end

  def code = response.parsed_body.dig("error", "code")

  test "sans le grant administratio : 403" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
  end

  test "le solde au cent sur toutes les dates ; les mouvements et leurs totaux, ceux de l'exercice" do
    mouvement("100,10", "in")
    mouvement("0,20", "out")
    mouvement("33,33", "out", date: Date.new(2025, 12, 31))
    mouvement("1 000,01", "in", date: Date.new(2025, 1, 1))

    c = lire(exercice: 2026)
    assert_equal({ "id" => @caisse.id, "nom" => @caisse.name, "structure_id" => @structure.id }, c["caisse"])
    # 10 010 − 20 − 3 333 + 100 001 : la somme signée, exacte au cent.
    assert_equal({ "cents" => 106_658, "entrees" => 110_011, "sorties" => 3_353, "negatif" => false }, c["solde"])
    assert_equal({ "du" => "2026-01-01", "au" => "2026-12-31" }, c["periode"])
    assert_equal({ "nombre" => 2, "entrees" => 10_010, "sorties" => 20, "net" => 9_990 }, c["totaux"])
    assert_equal [ -20, 10_010 ].sort, c["lignes"].map { _1["amount_cents"] }.sort
    assert_equal "caisse", c.dig("colonnes", "table")
    assert_not_includes c.dig("colonnes", "ordre"), "account"
    assert_equal "Entrée", c.dig("colonnes", "libelles", "credit")
    assert_equal @structure.id, c.dig("contexte", "structure", "id"), "la barre montre la structure regardée"
    assert_includes c["grand_livre_url"], "cash_account_id=#{@caisse.id}"

    assert_equal 4, lire(exercice: "tous").dig("totaux", "nombre"), "« tous » : toutes les dates"
  end

  test "un solde négatif est signalé, comme la v1" do
    mouvement("5", "out")
    assert lire.dig("solde", "negatif")
  end

  test "une caisse par structure, créée à la demande ; une structure d'un autre hub retombe sur la structure par défaut" do
    autre = @hub.structures.create!(name: "Autre structure")
    mouvement("5", "in")
    c = lire(structure_id: autre.id)
    assert_equal autre.id, c.dig("caisse", "structure_id")
    assert_not_equal @caisse.id, c.dig("caisse", "id")
    assert_equal [ 0, [] ], [ c.dig("solde", "cents"), c["lignes"] ]

    etrangere = hubs(:catalunya).structures.create!(name: "Ailleurs")
    c = lire(structure_id: etrangere.id)
    assert_equal @caisse.id, c.dig("caisse", "id")
    assert_equal 1, c["lignes"].size
  end

  test "la caisse affichée est celle de la structure demandée : son solde, jamais celui de la caisse par défaut" do
    ygg = @hub.structures.create!(name: "Yggdrasil ASBL", vat_regime: "franchise", position: 1)
    mouvement("11", "in")
    mouvement("42", "in", caisse: CashAccount.caisse_for(@hub, structure: ygg))
    assert_equal 4_200, lire(structure_id: ygg.id).dig("solde", "cents")
    assert_equal 1_100, lire.dig("solde", "cents"), "sans structure demandée : celle du hub"
  end

  test "rien d'un autre hub : sa caisse ne compte pas dans la nôtre" do
    ailleurs = CashAccount.caisse_for(hubs(:catalunya))
    mouvement("7", "in", caisse: ailleurs)
    mouvement("3", "in")
    c = lire(exercice: 2026)
    assert_equal 300, c.dig("solde", "cents")
    assert_equal [ @caisse.id ], c["lignes"].map { _1["cash_account_id"] }.uniq
  end

  test "le verrou d'exercice : la ligne le dit, la saisie et la suppression sont refusées" do
    ancien = mouvement("12", "out", date: Date.new(2025, 6, 1))
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31)).update_column(:status, "closed")

    c = lire(exercice: 2025)
    assert_equal [ { "du" => "2025-01-01", "au" => "2025-12-31", "libelle" => FiscalYear.last.label } ], c["clotures"]
    ligne = c["lignes"].sole
    assert ligne["fiscal_locked"]
    assert_not ligne["deletable"]
    assert_equal %w[memo], ligne["edit_fields"]

    post "/api/v1/administratio/transactions", params: { cash_account_id: @caisse.id, date: "2025-03-01", direction: "in", amount_euros: "10" },
                                                headers: MEME_ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code

    patch "/api/v1/administratio/transactions/#{ancien.id}/field", params: { field: "debit", value: "13" }, headers: MEME_ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal 1_200, ancien.reload.amount_cents.abs
  end

  test "la saisie de la caisse : montant lu strictement, jamais arrondi ni mis à zéro" do
    post "/api/v1/administratio/transactions", params: { cash_account_id: @caisse.id, date: "2026-03-01", direction: "out",
                                                        amount_euros: "1 234,56", counterpart: "Exemple" }, headers: MEME_ORIGINE, as: :json
    assert_response :created
    assert_equal(-123_456, response.parsed_body.dig("transaction", "amount_cents"))

    %w[12,345 abc 1.234].each do |illisible|
      assert_no_difference -> { @caisse.transactions.count } do
        post "/api/v1/administratio/transactions", params: { cash_account_id: @caisse.id, date: "2026-03-01", direction: "in", amount_euros: illisible },
                                                    headers: MEME_ORIGINE, as: :json
      end
      assert_response :unprocessable_content, illisible
    end
  end

  test "la cellule Entrée ou Sortie : « 1 234,56 » se lit, « 12,345 » est refusé sans rien changer" do
    tx = mouvement("10", "in")
    patch "/api/v1/administratio/transactions/#{tx.id}/field", params: { field: "debit", value: "1 234,56" }, headers: MEME_ORIGINE, as: :json
    assert_response :success
    assert_equal(-123_456, tx.reload.amount_cents)
    assert_equal(-123_456, response.parsed_body.dig("transaction", "amount_cents"))

    patch "/api/v1/administratio/transactions/#{tx.id}/field", params: { field: "credit", value: "12,345" }, headers: MEME_ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal(-123_456, tx.reload.amount_cents)
  end

  test "une ligne née d'une pièce payée en espèces garde date et montant, ne se supprime pas" do
    tx = mouvement("8", "out", source: "cash_expense")
    ligne = lire(exercice: 2026)["lignes"].sole
    assert_equal [ "cash_piece", false ], ligne.values_at("frozen", "deletable")
    assert_equal %w[counterpart memo category], ligne["edit_fields"]
    assert_equal tx.id, ligne["id"]
  end

  test "la ligne partagée garde les cellules figées de la v1" do
    assert_equal Administratio::TransactionsController::CHAMPS_FIGES, Administratio::MouvementLigne::CHAMPS_FIGES
  end
end
