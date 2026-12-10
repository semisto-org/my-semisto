require "test_helper"

# Les règles que portaient les tests de la page Rapprochement v1 (retirée par
# la redirection vers l'écran React), reprises sur l'API que l'écran lit : ce
# que dit chaque proposition (date, écart en jours, raisons), les vieilles
# pièces déjà soldées repliées, la recherche d'une autre pièce et son écart, le
# paiement de la TVA proposé puis rapproché, le mouvement de caisse généré par
# une dépense cash qui n'entre jamais dans la file.
class ApiAdministratioRapprochementReglesV1Test < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    grant!(@user, :administratio, hub: @hub)
    token = ApiToken.create!(user: @user, hub: @hub, name: "regles v1", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{token.raw_token}" }
    @structure = Structure.default_for(@hub)
    @caisse = CashAccount.caisse_for(@hub)
  end

  def body = response.parsed_body
  def file = body["movements"].index_by { _1["id"] }
  def file!(**params) = get("/api/v1/administratio/reconciliation", params: params, headers: @auth)

  test "une proposition dit sa date, son écart en jours, ses raisons, et son indice est sûr" do
    @hub.expenses.create!(name: "Facture terreau", supplier: "Jardinerie Exemple", amount_excl_vat_euros: "100", vat_rate: "6",
                          payment_type: "bank_transfer", status: "processing", invoice_date: Date.current - 2)
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "106", direction: "out", counterpart: "JARDINERIE EXEMPLE")
    file!
    assert_response :success
    ligne = file[tx.id]
    proposition = ligne["propositions"].sole
    assert_equal "Facture terreau", proposition["title"]
    assert_equal (Date.current - 2).iso8601, proposition["date"]
    assert_equal 2, proposition["days_apart"].abs
    assert_includes proposition["reasons"], "même contrepartie"
    assert_equal "sur", ligne.dig("hint", "level")
    assert_equal true, ligne["ready"]
  end

  test "les vieilles pièces déjà encaissées du même montant sont des propositions faibles, avec leur alerte, et l'indice est faible" do
    6.times do |i|
      @hub.revenues.create!(name: "Vente comptoir · 1× Caragana", amount_excl_vat_euros: "49", vat_rate: "0",
                            payment_method: "bank_transfer", status: "received", date: Date.current - 300 - i,
                            received_at: Date.current - 300 - i)
    end
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "49", direction: "in", counterpart: "BRASSEUR - BOMBO",
                                      memo: "Caragana vendu aux Hortifolies")
    file!
    ligne = file[tx.id]
    assert_equal 6, ligne["propositions"].size
    assert_equal [ "faible" ], ligne["propositions"].map { _1["level"] }.uniq
    assert ligne["propositions"].all? { |p| p["settled"] }
    assert ligne["propositions"].all? { |p| p["warnings"].any? { |a| a.start_with?("déjà encaissée le") } }
    assert_equal "faible", ligne.dig("hint", "level")
    assert_equal false, ligne["ready"]
  end

  test "chercher une autre pièce, même d'un montant différent : l'écart est signé" do
    @hub.expenses.create!(name: "Location mini-pelle", supplier: "Loxam", amount_excl_vat_euros: "400", vat_rate: "0",
                          payment_type: "bank_transfer", status: "processing", invoice_date: Date.current)
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "389,20", direction: "out", counterpart: "LOXAM NAMUR")
    get "/api/v1/administratio/reconciliation/search", params: { transaction_id: tx.id, q: "loxam" }, headers: @auth
    assert_response :success
    assert_equal 1_080, body["results"].sole["amount_gap_cents"].abs
  end

  test "le paiement de la TVA propose la déclaration déposée, se rapproche, la marque payée et se lit dans les rapprochés" do
    declaration = @hub.vat_declarations.create!(structure: @structure, year: 2026, quarter: 2,
                                                filed_on: Date.new(2026, 7, 20), balance_cents: 35_617)
    tx = @caisse.transactions.create!(date: Date.new(2026, 7, 23), amount_euros: "356.17", direction: "out",
                                      counterpart: "Recettes TVA 2026")
    file!
    proposition = file[tx.id]["propositions"].sole
    assert_equal "vat_declaration", proposition["kind"]
    assert_match(/Déclaration TVA T2 2026/, proposition["title"])
    assert_includes proposition["url"], "quarter=2026-T2"

    post "/api/v1#{proposition.dig('action', 'path')}", params: proposition.dig("action", "params"), headers: @auth, as: :json
    assert_response :success
    assert_equal Date.new(2026, 7, 23), declaration.reload.paid_on

    file!(view: "reconciled")
    rapproche = file[tx.id]["reconciled_document"]
    assert_equal "VatDeclaration", rapproche["type"]
    assert_match(/Déclaration TVA T2 2026/, rapproche["name"])
    assert_includes rapproche["url"], "quarter=2026-T2"
  end

  test "les mouvements de caisse générés par une dépense cash ne sont pas à rapprocher" do
    @hub.expenses.create!(name: "Cash", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "cash", status: "paid")
    assert_equal 0, @hub.transactions.to_reconcile.count
    file!
    assert_equal [], body["movements"]
  end

  test "la vue des écartés liste le mouvement écarté, qui se remet dans la file" do
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "3,50", direction: "out", counterpart: "Frais bancaires", status: "ignored")
    file!(view: "ignored")
    assert_equal [ tx.id ], body["movements"].pluck("id")
    post "/api/v1/administratio/transactions/#{tx.id}/restore", headers: @auth, as: :json
    assert_response :success
    assert_equal "unmatched", tx.reload.status
  end
end
