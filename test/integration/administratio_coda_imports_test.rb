require "test_helper"
require_relative "../test_helpers/coda_test_helper"

# Audit comptable (priorité 7) — l'écran Import CODA : déposer, aperçu (rien
# d'écrit), importer, relire le contrôle, défaire ; et la même chose par l'API.
class AdministratioCodaImportsTest < ActionDispatch::IntegrationTest
  include CodaTestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @bank = @hub.cash_accounts.create!(name: "Triodos", kind: "bank")
    @text = coda_text([
      { date: Date.new(2026, 10, 2), amount_cents: 150_00, name: "JEANNE DUPONT", account: "BE68539007547034", communication: "123456789012", structured: true },
      { date: Date.new(2026, 10, 6), amount_cents: -42_50, name: "PEPINIERE DU BOIS", account: "BE71096123456769", communication: "Facture F-118" }
    ])
  end

  # La liste des imports et la fiche d'un import sont en React ; le dépôt (aperçu, import) et
  # « défaire » restent des gestes v1. Ce que l'écran montre (liste vide, historique,
  # contrôle de solde, mouvements) est prouvé par `api_my_administratif_reglages_test.rb`.
  test "la liste et la fiche d'un import redirigent vers React" do
    get administratio_coda_imports_path
    assert_redirected_to "/app/administratif/coda"
    import = CodaImport.import!(cash_account: @bank, text: @text, filename: "triodos.cod", user: @user)
    get administratio_coda_import_path(import)
    assert_redirected_to "/app/administratif/coda?import=#{import.id}"
  end

  test "déposer, voir l'aperçu, importer, défaire" do
    get administratio_transactions_path
    assert_select "[data-testid=coda-import-link]"

    file = Rack::Test::UploadedFile.new(StringIO.new(@text.b), "application/octet-stream", true, original_filename: "triodos.cod")
    post administratio_coda_imports_path, params: { cash_account_id: @bank.id, file: file }
    assert_response :success
    assert_select "[data-testid=coda-count-create]", text: "2"
    assert_select "[data-testid=coda-iban-set]", text: /BE26112233445529/
    assert_equal 0, @bank.transactions.count

    post administratio_coda_imports_path, params: { cash_account_id: @bank.id, content: @text, filename: "triodos.cod", confirm: "1" }
    import = @hub.coda_imports.last
    assert_redirected_to administratio_coda_import_path(import)
    assert_equal 2, @bank.transactions.where(coda_import_id: import.id).count
    assert_equal @user, import.imported_by

    delete administratio_coda_import_path(import)
    assert_redirected_to administratio_coda_import_path(import)
    assert import.reload.undone?
    assert_equal 0, @bank.transactions.count
  end

  test "un fichier illisible est refusé avec son motif" do
    post administratio_coda_imports_path, params: { cash_account_id: @bank.id, content: "bonjour" }
    assert_redirected_to administratio_coda_imports_path
    assert_match "CODA", flash[:alert]
  end

  test "l'API : aperçu, import, lecture, défaire" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "coda", scopes: %w[administratio])
    headers = { "Authorization" => "Bearer #{token.raw_token}" }
    post api_v1_administratio_coda_imports_path, params: { cash_account_id: @bank.id, content: @text, dry_run: true }, headers: headers, as: :json
    assert_response :success
    preview = response.parsed_body["preview"]
    assert_equal [ 2, "create" ], [ preview["create_count"], preview.dig("movements", 0, "action") ]
    assert_equal 0, @bank.transactions.count

    post api_v1_administratio_coda_imports_path, params: { cash_account_id: @bank.id, content: @text, filename: "a.cod" }, headers: headers, as: :json
    assert_response :created
    body = response.parsed_body["coda_import"]
    assert_equal [ 2, 0 ], [ body["created_count"], body["balance_gap_cents"] ]
    assert_equal 2, body["transaction_ids"].size

    post api_v1_administratio_coda_imports_path, params: { cash_account_id: @bank.id, content: "x" }, headers: headers, as: :json
    assert_response :unprocessable_content
    assert_equal "coda_refused", response.parsed_body.dig("error", "code")

    get api_v1_administratio_coda_imports_path, headers: headers
    assert_equal 1, response.parsed_body["coda_imports"].size
    delete api_v1_administratio_coda_import_path(body["id"]), headers: headers
    assert response.parsed_body.dig("coda_import", "undone_at").present?
  end
end
