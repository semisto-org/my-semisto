require "test_helper"

# v2 : l'écran Mouvements d'Administratif. La coquille et les colonnes
# (`/api/v1/my/administration/transactions`), le journal et la suppression du
# tiroir (`…/mouvements/:id`) ; les rangées passent par l'API du grand livre
# (#76). Et la saisie d'un montant de mouvement : lue par `MontantSaisi`,
# jamais arrondie, jamais 0.
class ApiMyAdministratifMouvementsTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/transactions".freeze
  GRAND_LIVRE = "/api/v1/administratio/transactions".freeze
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

  def mouvement(euros = "12", direction = "out", date: Date.new(2026, 3, 10), **attrs)
    @caisse.transactions.create!(date: date, amount_euros: euros, direction: direction, counterpart: "Exemple", **attrs)
  end

  test "sans le grant administratio : 403" do
    tx = mouvement
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{tx.id}"
    assert_response :forbidden
  end

  test "la coquille : barre (Mouvements vers la v2), exercice, colonnes de la personne" do
    get URL, params: { fiscal_year: "2026" }
    assert_response :success
    corps = response.parsed_body["administratif_mouvements"]
    assert_equal 2026, corps.dig("contexte", "exercice")
    entree = corps.dig("barre", "groupes").flat_map { _1["entrees"] }.find { _1["cle"] == "transactions" }
    assert_match %r{\A/app/administration/transactions\?}, entree["url"]
    assert_equal "transactions", corps.dig("colonnes", "table")
    assert_includes corps.dig("colonnes", "ordre"), "credit"
    assert_includes corps.dig("colonnes", "requises"), "counterpart"
  end

  test "les colonnes : retenues par personne, la contrepartie ne se masque pas, retour au défaut" do
    ordre = %w[counterpart date] + (Administratio::TableColumns::TABLES["transactions"][:columns] - %w[counterpart date])
    patch "/api/v1/my/administration/columns/transactions", params: { order: ordre, hidden: %w[memo counterpart] }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal %w[memo], @user.reload.view_preference("administratio:columns:transactions")["hidden"], "la contrepartie ne se masque pas"
    get URL
    assert_equal %w[counterpart date], response.parsed_body.dig("administratif_mouvements", "colonnes", "ordre").first(2)

    delete "/api/v1/my/administration/columns/transactions", as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert response.parsed_body.dig("colonnes", "defaut")
  end

  test "le tiroir : journal et suppression (motif d'une saisie manuelle, refus d'un rapproché ou d'une pièce en espèces)" do
    tx = mouvement
    get "#{URL}/#{tx.id}"
    assert_response :success
    m = response.parsed_body["mouvement"]
    assert_equal({ "possible" => true, "motif_requis" => true, "refus" => nil }, m["suppression"])
    assert_equal "created", m["journal"].first["action"]
    assert_nil m["exercice_cloture"]

    depense = @hub.expenses.create!(name: "Plants", supplier: "Pépinière Exemple", amount_excl_vat_euros: "12", vat_rate: "exempt",
                                    status: "planned", payment_type: "bank_transfer", invoice_date: Date.new(2026, 3, 10), structure: @structure)
    tx.reconcile_with!(depense)
    get "#{URL}/#{tx.id}"
    assert_equal({ "possible" => false, "motif_requis" => true, "refus" => "rapprochee" }, response.parsed_body.dig("mouvement", "suppression"))
  end

  test "dans un exercice clôturé, le tiroir le dit et la suppression est refusée" do
    tx = mouvement(date: Date.new(2025, 6, 1))
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31)).update_column(:status, "closed")
    get "#{URL}/#{tx.id}"
    m = response.parsed_body["mouvement"]
    assert_equal "exercice_cloture", m.dig("suppression", "refus")
    assert m["exercice_cloture"].present?
  end

  test "un mouvement d'un autre hub : 404" do
    autre = CashAccount.caisse_for(hubs(:catalunya), structure: Structure.default_for(hubs(:catalunya)))
    tx = autre.transactions.create!(date: Date.new(2026, 3, 10), amount_euros: "5", direction: "in", counterpart: "Ailleurs")
    get "#{URL}/#{tx.id}"
    assert_response :not_found
  end

  test "un montant de mouvement : « 12.345,67 » se lit, « 1.234 » et « abc » refusent, jamais 0 ni arrondi" do
    tx = Transaction.new(cash_account: @caisse, date: Date.current, direction: "out", counterpart: "X")
    tx.amount_euros = "12.345,67"
    assert_equal(-1_234_567, (tx.valid? && tx.amount_cents))
    [ "1.234", "abc", "12,345" ].each do |saisie|
      tx.amount_euros = saisie
      assert_not tx.valid?, saisie
      assert tx.errors.of_kind?(:amount_euros, :montant_illisible), saisie
    end
    tx.amount_euros = "1 234,56"
    assert tx.valid?
    assert_equal(-123_456, tx.amount_cents)
  end

  test "la saisie et la cellule du grand livre lisent les milliers ; un montant illisible est un 422" do
    post GRAND_LIVRE, params: { amount_euros: "1.234,50", direction: "in", date: "2026-03-10", counterpart: "Client" }, as: :json, headers: MEME_ORIGINE
    assert_response :created
    tx = @caisse.transactions.order(:id).last
    assert_equal 123_450, tx.amount_cents

    post GRAND_LIVRE, params: { amount_euros: "1.234", direction: "in", date: "2026-03-10", counterpart: "Client" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal 1, @caisse.transactions.where(counterpart: "Client").count

    patch "#{GRAND_LIVRE}/#{tx.id}/field", params: { field: "debit", value: "12.345,67" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal(-1_234_567, tx.reload.amount_cents)
    patch "#{GRAND_LIVRE}/#{tx.id}/field", params: { field: "debit", value: "1.234" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal(-1_234_567, tx.reload.amount_cents)
  end
end
