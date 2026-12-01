require "test_helper"

# Audit comptable 2026-10-20 (priorité 1, « inaltérabilité ») — le numéro de
# pièce, le journal des pièces et la suppression encadrée, par l'écran comme par
# l'API.
class AdministratioPieceJournalTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
  end

  def expense!(**attrs)
    @hub.expenses.create!({ name: "Terreau", amount_excl_vat_euros: "100", vat_rate: "21",
                            status: "processing", invoice_date: Date.new(2026, 3, 2) }.merge(attrs))
  end

  def revenue!(**attrs)
    @hub.revenues.create!({ name: "Formation", amount_excl_vat_cents: 17_500, vat_rate: "0",
                            status: "confirmed", date: Date.new(2026, 3, 2) }.merge(attrs))
  end

  def upload(name = "facture.png")
    fixture_file_upload(name, name.end_with?(".pdf") ? "application/pdf" : "image/png")
  end

  # ── Numéro de pièce ─────────────────────────────────────────────────────────

  test "une pièce entrée dans les comptes reçoit un numéro continu par structure et par année" do
    a = expense!
    b = expense!(invoice_date: Date.new(2026, 1, 5))
    c = expense!(invoice_date: Date.new(2025, 12, 30))
    assert_equal "D-2026-0001", a.piece_reference
    assert_equal "D-2026-0002", b.piece_reference, "l'ordre d'enregistrement fait foi, pas la date"
    assert_equal "D-2025-0001", c.piece_reference, "chaque année a sa suite"
    assert_equal "R-2026-0001", revenue!.piece_reference, "les recettes ont leur propre suite"
  end

  test "une dépense prévue et une recette brouillon n'ont pas de numéro avant d'entrer dans les comptes" do
    planned = expense!(status: "planned")
    draft = revenue!(status: "draft")
    assert_nil planned.piece_reference
    assert_nil draft.piece_reference
    planned.update!(status: "processing")
    draft.update!(status: "confirmed")
    assert_equal "D-2026-0001", planned.piece_reference
    assert_equal "R-2026-0001", draft.piece_reference
  end

  test "chaque structure a sa suite, et changer de structure renumérote" do
    other = @hub.structures.create!(name: "Yggdrasil ASBL", vat_regime: "franchise")
    a = expense!
    b = expense!(structure: other)
    assert_equal "D-2026-0001", a.piece_reference
    assert_equal "D-2026-0001", b.piece_reference
    a.update!(structure: other)
    assert_equal "D-2026-0002", a.piece_reference
  end

  test "le numéro d'une pièce supprimée n'est jamais redonné" do
    a = expense!
    a.deletion_reason = "Doublon"
    a.destroy!
    assert_equal "D-2026-0002", expense!.piece_reference
  end

  test "deux pièces saisies au même instant ne partagent jamais un numéro (contrainte en base)" do
    a = expense!
    b = expense!
    assert_raises(ActiveRecord::RecordNotUnique) { b.update_columns(piece_number: a.piece_number) }
  end

  test "la liste et la fiche montrent le numéro de pièce" do
    ex = expense!
    get administratio_expenses_path
    assert_select "[data-testid=expense-piece-number]", text: ex.piece_reference
    get administratio_expense_path(ex)
    assert_select "[data-testid=expense-detail-piece-number]", text: ex.piece_reference
  end

  # ── Journal ─────────────────────────────────────────────────────────────────

  test "création, modification, ajout et retrait de justificatif passent au journal, avec qui et par où" do
    post administratio_expenses_path, params: { expense: {
      name: "Plants", amount_excl_vat_euros: "50", vat_rate: "6", status: "processing", payment_type: "bank_transfer",
      expense_type: "merchandise", billing_zone: "belgium", invoice_date: Date.current, documents: [ upload ]
    } }
    ex = @hub.expenses.order(:id).last
    patch administratio_expense_path(ex), params: { expense: { amount_excl_vat_euros: "60" } }
    attachment = ex.documents.attachments.first
    delete document_administratio_expense_path(ex, attachment_id: attachment.id)

    events = ex.journal_events.to_a
    assert_equal %w[created document_added updated document_removed], events.map(&:action)
    assert events.all? { |e| e.source == "ui" && e.user_id == @user.id && e.actor_name == @user.full_name }
    assert_equal [ 5000, 6000 ], events[2].changeset["amount_excl_vat_cents"]
    assert_equal ex.piece_reference, events[0].piece_reference
    assert ActiveStorage::Blob.exists?(attachment.blob_id), "le justificatif retiré est conservé"
    assert_equal attachment.blob_id, events[3].changeset["documents"][0]["blob_id"]
  end

  test "un changement des lignes multi-taux est journalisé avant → après" do
    ex = expense!(lines_attributes: [ { label: "Plants", amount_euros: "10", vat_rate: "6" } ])
    line = ex.lines.first
    ex.update!(lines_attributes: [ { id: line.id, label: "Plants fruitiers", amount_euros: "10", vat_rate: "6" } ])
    change = ex.journal_events.last.changeset["lines"]
    assert_equal "Plants", change[0].first["label"]
    assert_equal "Plants fruitiers", change[1].first["label"]
  end

  test "la fiche montre l'historique de la pièce" do
    ex = expense!
    ex.update!(name: "Terreau bio")
    get administratio_expense_path(ex)
    assert_select "[data-testid=piece-journal-event]", 2
    assert_select "[data-testid=piece-journal]", text: /Terreau bio/
  end

  test "une ligne du journal ne se modifie ni ne se supprime" do
    event = expense!.journal_events.first
    assert_raises(ActiveRecord::ReadOnlyRecord) { event.update!(reason: "réécrit") }
    assert_raises(ActiveRecord::ReadOnlyRecord) { event.destroy }
  end

  test "la chaîne d'empreintes dit où le journal a été réécrit en base" do
    expense!
    second = expense!.journal_events.first
    expense!
    assert_nil FinanceAuditEvent.verify_chain(@hub)
    FinanceAuditEvent.where(id: second.id).update_all(reason: "réécrit en douce")
    assert_equal second.sequence, FinanceAuditEvent.verify_chain(@hub).sequence
  end

  test "les journaux de deux hubs ne se mêlent pas" do
    expense!
    hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_cents: 100, vat_rate: "0", status: "processing")
    assert_equal [ 1 ], FinanceAuditEvent.where(hub_id: @hub.id).pluck(:sequence)
    assert_equal [ 1 ], FinanceAuditEvent.where(hub_id: hubs(:catalunya).id).pluck(:sequence)
  end

  # ── Suppression encadrée ────────────────────────────────────────────────────

  test "supprimer une pièce numérotée exige un motif, et le journal la garde entière avec ses justificatifs" do
    ex = expense!(lines_attributes: [ { label: "Plants", amount_euros: "10", vat_rate: "6" } ])
    ex.documents.attach(upload("document.pdf"))
    blob_id = ex.documents.attachments.first.blob_id

    delete administratio_expense_path(ex)
    assert_redirected_to administratio_expense_path(ex)
    assert @hub.expenses.exists?(ex.id), "sans motif, la pièce reste"

    delete administratio_expense_path(ex), params: { deletion_reason: "Doublon de D-2026-0002" }
    assert_redirected_to administratio_expenses_path
    assert_not @hub.expenses.exists?(ex.id)

    event = FinanceAuditEvent.for_piece(ex).last
    assert_equal "deleted", event.action
    assert_equal "Doublon de D-2026-0002", event.reason
    assert_equal "Terreau", event.snapshot["name"]
    assert_equal "Plants", event.snapshot["lines"].first["label"]
    assert_equal blob_id, event.snapshot["documents"].first["blob_id"]
    assert ActiveStorage::Blob.exists?(blob_id), "le justificatif d'une pièce supprimée est conservé"
  end

  test "une dépense prévue (sans numéro) se supprime sans motif, mais passe au journal" do
    ex = expense!(status: "planned")
    delete administratio_expense_path(ex)
    assert_not @hub.expenses.exists?(ex.id)
    assert_equal "deleted", FinanceAuditEvent.for_piece(ex).last.action
  end

  test "une pièce rapprochée ne se supprime pas, même avec un motif" do
    rev = revenue!
    tx = CashAccount.caisse_for(@hub).transactions.create!(date: Date.current, amount_cents: rev.total_incl_vat_cents)
    tx.reconcile_with!(rev)
    delete administratio_revenue_path(rev), params: { deletion_reason: "Erreur" }
    assert @hub.revenues.exists?(rev.id)
    assert_match "rapprochée", flash[:alert]
  end

  test "un mouvement saisi se supprime avec un motif ; rapproché ou né de la caisse, jamais" do
    caisse = CashAccount.caisse_for(@hub)
    tx = caisse.transactions.create!(date: Date.current, amount_euros: "5", direction: "out")
    delete administratio_transaction_path(tx)
    assert Transaction.exists?(tx.id), "sans motif, le mouvement reste"
    delete administratio_transaction_path(tx), params: { deletion_reason: "Mauvais compte" }
    assert_not Transaction.exists?(tx.id)
    assert_equal "Mauvais compte", FinanceAuditEvent.for_piece(tx).last.reason

    cash = expense!(payment_type: "cash", status: "paid")
    delete administratio_transaction_path(cash.cash_transaction), params: { deletion_reason: "Essai" }
    assert Transaction.exists?(cash.cash_transaction_id)
  end

  test "la fiche propose la suppression avec motif, ou dit pourquoi elle est impossible" do
    ex = expense!
    get administratio_expense_path(ex)
    assert_select "[data-testid=piece-deletion-reason][required]"
    tx = CashAccount.caisse_for(@hub).transactions.create!(date: Date.current, amount_cents: -ex.total_incl_vat_cents)
    tx.reconcile_with!(ex)
    get administratio_expense_path(ex)
    assert_select "[data-testid=piece-deletion-locked]"
    assert_select "[data-testid=piece-deletion-reason]", 0
  end

  test "la suppression du hub entier n'est pas un geste comptable : ni garde ni journal" do
    ex = expense!
    ex.destroyed_by_association = Hub.reflect_on_association(:expenses)
    assert_no_difference -> { FinanceAuditEvent.count } do
      ex.destroy!
    end
  end

  # ── API ─────────────────────────────────────────────────────────────────────

  test "l'API expose le numéro, exige le motif à la suppression et lit le journal" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    ex = expense!

    get "/api/v1/administratio/expenses/#{ex.id}", headers: auth
    assert_equal ex.piece_reference, JSON.parse(response.body).dig("expense", "piece_reference")

    delete "/api/v1/administratio/expenses/#{ex.id}", headers: auth
    assert_response :unprocessable_content
    assert_equal "undeletable", JSON.parse(response.body).dig("error", "code")

    delete "/api/v1/administratio/expenses/#{ex.id}", params: { reason: "Doublon" }, headers: auth
    assert_response :no_content

    get "/api/v1/administratio/journal", params: { auditable_type: "Expense", auditable_id: ex.id }, headers: auth
    body = JSON.parse(response.body)
    assert_equal %w[deleted created], body["events"].map { |e| e["action"] }
    assert_equal "api", body["events"].first["source"]
    assert_equal "Doublon", body["events"].first["reason"]
    assert body.dig("chain", "intact")
  end

  test "le journal de l'API ne montre que le hub du jeton" do
    other = hubs(:catalunya)
    foreign = other.expenses.create!(name: "Ailleurs", amount_excl_vat_cents: 100, vat_rate: "0", status: "processing")
    token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    get "/api/v1/administratio/journal", headers: auth
    assert_not_includes JSON.parse(response.body)["events"].map { |e| e["auditable_id"] }, foreign.id
    get "/api/v1/administratio/journal/#{FinanceAuditEvent.for_piece(foreign).first.id}", headers: auth
    assert_response :not_found
  end
end
