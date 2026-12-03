require "test_helper"

# Administratio (finances) inc. 5 — le RAPPROCHEMENT : rattacher un mouvement du grand
# livre à une dépense/recette (correspondance par montant exact) + soldage automatique.
class AdministratioReconciliationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @caisse = CashAccount.caisse_for(@hub)
  end

  test "la page de rapprochement rend l'en-tête" do
    get administratio_reconciliation_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.reconciliation.title")
  end

  test "un mouvement débit propose la dépense de même montant" do
    @hub.expenses.create!(name: "Facture terreau", amount_excl_vat_euros: "100", vat_rate: "6", payment_type: "bank_transfer", status: "processing", invoice_date: Date.current)
    @caisse.transactions.create!(date: Date.current, amount_euros: "106", direction: "out", counterpart: "Jardinerie")
    get administratio_reconciliation_path
    assert_response :success
    assert_select "[data-testid=reconcile-item]"
    assert_select "[data-testid=reconcile-suggestion]"
    assert_match "Facture terreau", response.body
  end

  # Rapprochement « parfait » (2026-10-20) — chaque proposition dit sa date, son
  # écart avec le mouvement et pourquoi elle est proposée ; les vieilles pièces
  # déjà soldées sont repliées au lieu de s'aligner en cartes identiques.
  test "une proposition affiche sa date, son écart et ses raisons" do
    @hub.expenses.create!(name: "Facture terreau", supplier: "Jardinerie Dewit", amount_excl_vat_euros: "100", vat_rate: "6",
                          payment_type: "bank_transfer", status: "processing", invoice_date: Date.current - 2)
    @caisse.transactions.create!(date: Date.current, amount_euros: "106", direction: "out", counterpart: "JARDINERIE DEWIT")
    get administratio_reconciliation_path
    assert_select "[data-testid=reconcile-proposition-date]", text: (Date.current - 2).strftime("%d/%m/%Y")
    assert_select "[data-testid=reconcile-proposition-meta]", text: /2 jours avant le mouvement/
    assert_select "[data-testid=reconcile-proposition]", text: /même contrepartie/
    assert_select "[data-testid=reconcile-indice]", text: "sûr"
  end

  test "les vieilles pièces déjà encaissées du même montant sont repliées" do
    6.times do |i|
      @hub.revenues.create!(name: "Vente comptoir · 1× Caragana", amount_excl_vat_euros: "49", vat_rate: "0",
                            payment_method: "bank_transfer", status: "received", date: Date.current - 300 - i,
                            received_at: Date.current - 300 - i)
    end
    @caisse.transactions.create!(date: Date.current, amount_euros: "49", direction: "in", counterpart: "BRASSEUR - BOMBO",
                                 memo: "Caragana vendu aux Hortifolies")
    get administratio_reconciliation_path
    assert_select "[data-testid=reconcile-seulement-faibles]", text: /6 pièces ont ce montant/
    assert_select "details[data-testid=reconcile-faibles]:not([open]) [data-testid=reconcile-proposition]", 6
    assert_select "[data-testid=reconcile-alerte]", text: /déjà encaissée le/, minimum: 6
    assert_select "[data-testid=reconcile-indice]", text: "à vérifier"
  end

  test "chercher une autre pièce, même d'un montant différent" do
    @hub.expenses.create!(name: "Location mini-pelle", supplier: "Loxam", amount_excl_vat_euros: "400", vat_rate: "0",
                          payment_type: "bank_transfer", status: "processing", invoice_date: Date.current)
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "389,20", direction: "out", counterpart: "LOXAM NAMUR")
    get administratio_reconciliation_path(tx: tx.id, chercher: "loxam")
    assert_select "[data-testid=reconcile-resultat]", 1
    assert_select "[data-testid=reconcile-resultat]", text: /écart \+10,80/
  end

  test "après un rapprochement, l'écran passe au mouvement suivant" do
    ex = @hub.expenses.create!(name: "Facture A", amount_excl_vat_euros: "11", vat_rate: "0", payment_type: "bank_transfer", status: "processing", invoice_date: Date.current)
    premier = @caisse.transactions.create!(date: Date.current, amount_euros: "11", direction: "out", counterpart: "Premier")
    second = @caisse.transactions.create!(date: Date.current - 1, amount_euros: "12", direction: "out", counterpart: "Second")
    premier.reconcile_with!(ex)
    get administratio_reconciliation_path(tx: premier.id, suivant: second.id)
    assert_select "[data-testid=reconcile-item][aria-current=true]", text: /Second/
  end

  # 2026-10-22 — le paiement de la TVA se rapproche de la déclaration déposée.
  test "le paiement de la TVA propose la déclaration, se rapproche et la marque payée" do
    declaration = @hub.vat_declarations.create!(structure: structures(:semisto_asbl), year: 2026, quarter: 2,
                                                filed_on: Date.new(2026, 7, 20), balance_cents: 35_617)
    tx = @caisse.transactions.create!(date: Date.new(2026, 7, 23), amount_euros: "356.17", direction: "out",
                                      counterpart: "Recettes TVA 2026")
    get administratio_reconciliation_path
    assert_select "[data-testid=reconcile-proposition]", text: /Déclaration TVA T2 2026/
    assert_select "[data-testid=reconcile-proposition] a[href*='quarter=2026-T2']"

    post reconcile_administratio_transaction_path(tx), params: { document_type: "VatDeclaration", document_id: declaration.id }
    assert_equal Date.new(2026, 7, 23), declaration.reload.paid_on
    get administratio_reconciliation_path(vue: "rapproches")
    assert_select "[data-testid=reconciled-row]", text: /Déclaration TVA · Déclaration TVA T2 2026/
    get administratio_transactions_path
    assert_select "[data-testid=movement-reconciled][href*='quarter=2026-T2']"
  end

  test "onglets écartés et rapprochés" do
    @caisse.transactions.create!(date: Date.current, amount_euros: "3,50", direction: "out", counterpart: "Frais bancaires", status: "ignored")
    get administratio_reconciliation_path(vue: "ecartes")
    assert_select "[data-testid=ignored-row]", text: /Frais bancaires/
    assert_select "[data-testid=restore-movement]"
    get administratio_reconciliation_path(vue: "rapproches")
    assert_response :success
  end

  test "rapprocher lie le mouvement ET solde la dépense (payée)" do
    ex = @hub.expenses.create!(name: "Facture", amount_excl_vat_euros: "100", vat_rate: "0", payment_type: "bank_transfer", status: "processing", invoice_date: Date.current)
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "100", direction: "out")
    post reconcile_administratio_transaction_path(tx), params: { document_type: "Expense", document_id: ex.id }
    assert_response :redirect
    assert_equal "matched", tx.reload.status
    assert_equal ex, tx.reconciled_document
    assert_equal "paid", ex.reload.status
    assert_equal 0, @hub.transactions.to_reconcile.count
  end

  test "un mouvement crédit propose la recette de même montant et la solde (encaissée)" do
    rev = @hub.revenues.create!(name: "Subside", amount_excl_vat_euros: "500", vat_rate: "0", payment_method: "bank_transfer", status: "confirmed", date: Date.current)
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "500", direction: "in")
    assert_includes tx.reconciliation_candidates, rev
    post reconcile_administratio_transaction_path(tx), params: { document_type: "Revenue", document_id: rev.id }
    assert_equal "received", rev.reload.status
  end

  test "défaire un rapprochement" do
    ex = @hub.expenses.create!(name: "F", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "bank_transfer", status: "processing")
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "10", direction: "out")
    tx.reconcile_with!(ex)
    delete reconcile_administratio_transaction_path(tx)
    assert_response :redirect
    assert_nil tx.reload.reconciled_document_id
    assert_equal "unmatched", tx.status
  end

  test "on ne peut pas rapprocher une pièce déjà rapprochée ailleurs" do
    ex = @hub.expenses.create!(name: "F", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "bank_transfer", status: "processing")
    tx1 = @caisse.transactions.create!(date: Date.current, amount_euros: "10", direction: "out")
    tx2 = @caisse.transactions.create!(date: Date.current, amount_euros: "10", direction: "out")
    tx1.reconcile_with!(ex)
    post reconcile_administratio_transaction_path(tx2), params: { document_type: "Expense", document_id: ex.id }
    assert_nil tx2.reload.reconciled_document_id
  end

  test "les mouvements de caisse générés par une dépense cash ne sont pas à rapprocher" do
    @hub.expenses.create!(name: "Cash", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "cash", status: "paid")
    assert_equal 0, @hub.transactions.to_reconcile.count
    get administratio_reconciliation_path
    assert_select "[data-testid=reconcile-item]", false
  end

  test "écarter un mouvement le sort de la file et le range dans les écartés" do
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "3,50", direction: "out", counterpart: "Frais bancaires")
    assert_equal 1, @hub.transactions.to_reconcile.count
    post ignore_administratio_transaction_path(tx)
    assert_response :redirect
    assert_equal "ignored", tx.reload.status
    assert_equal 0, @hub.transactions.to_reconcile.count
    assert_equal 1, @hub.transactions.ignored_manual.count
  end

  test "remettre un mouvement écarté dans la file" do
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "3,50", direction: "out", status: "ignored")
    post restore_administratio_transaction_path(tx)
    assert_equal "unmatched", tx.reload.status
    assert_equal 1, @hub.transactions.to_reconcile.count
  end

  test "le grand livre signale les mouvements rapprochés (pas les non rapprochés)" do
    ex = @hub.expenses.create!(name: "Facture", amount_excl_vat_euros: "9", vat_rate: "0", payment_type: "bank_transfer", status: "processing")
    matched = @caisse.transactions.create!(date: Date.current, amount_euros: "9", direction: "out", counterpart: "Réglée")
    matched.reconcile_with!(ex)
    plain = @caisse.transactions.create!(date: Date.current, amount_euros: "5", direction: "out", counterpart: "Simple espèces")
    get administratio_transactions_path
    assert_response :success
    assert_select "[data-testid=movement-reconciled]"          # la rapprochée est signalée
    assert_select "[data-testid=movement-to-reconcile]", false # pas de harcèlement sur les autres
  end

  test "isolation hub : impossible de rapprocher avec la pièce d'un autre hub" do
    other_ex = hubs(:catalunya).expenses.create!(name: "Autre", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "bank_transfer")
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "10", direction: "out")
    post reconcile_administratio_transaction_path(tx), params: { document_type: "Expense", document_id: other_ex.id }
    assert_nil tx.reload.reconciled_document_id
  end

  # Créer la pièce depuis un mouvement puis revenir (page TVA) : un retour qui
  # sortirait de l'application (« //hote », « /\hote ») retombe sur la liste,
  # au lieu d'une 500 (OpenRedirectError) après la création et le rapprochement.
  test "créer une dépense depuis un mouvement : un retour hors de l'application retombe sur la liste" do
    [ "//evil.example", "/\\evil.example" ].each do |retour|
      tx = @caisse.transactions.create!(date: Date.current, amount_euros: "40", direction: "out")
      post administratio_expenses_path, params: { reconcile_transaction_id: tx.id, return_to: retour, expense: {
        name: "Plants", amount_excl_vat_euros: "40", vat_rate: "0", status: "processing", payment_type: "bank_transfer",
        expense_type: "merchandise", billing_zone: "belgium", invoice_date: Date.current
      } }
      assert_redirected_to administratio_expenses_path, retour
      assert_equal "matched", tx.reload.status
    end
    tx = @caisse.transactions.create!(date: Date.current, amount_euros: "40", direction: "out")
    post administratio_expenses_path, params: { reconcile_transaction_id: tx.id, return_to: "/administratio/tva?quarter=2026-Q3", expense: {
      name: "Plants", amount_excl_vat_euros: "40", vat_rate: "0", status: "processing", payment_type: "bank_transfer",
      expense_type: "merchandise", billing_zone: "belgium", invoice_date: Date.current
    } }
    assert_redirected_to "/administratio/tva?quarter=2026-Q3"
  end

  test "créer une recette depuis un mouvement : un retour hors de l'application retombe sur la liste" do
    [ "//evil.example", "/\\evil.example" ].each do |retour|
      tx = @caisse.transactions.create!(date: Date.current, amount_euros: "70", direction: "in")
      post administratio_revenues_path, params: { reconcile_transaction_id: tx.id, return_to: retour, revenue: {
        name: "Subside", amount_excl_vat_euros: "70", vat_rate: "0", payment_method: "bank_transfer", status: "confirmed", date: Date.current
      } }
      assert_redirected_to administratio_revenues_path, retour
      assert_equal "matched", tx.reload.status
    end
  end
end
