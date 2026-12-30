require "test_helper"

# #404 — icône de rapprochement dans les listes, fiche de la pièce (modale turbo-frame
# + page pleine), colonne « Taux TVA » et filtre par pôle des dépenses.
class AdministratioDocumentDetailTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @account = CashAccount.create!(hub: @hub, name: "Compte courant", kind: "bank")
    @expense = @hub.expenses.create!(name: "Terreau bio 40L", supplier: "Delbard",
                                     amount_excl_vat_euros: "100", vat_rate: "21", category: "Matériel",
                                     status: "processing", payment_type: "bank_transfer",
                                     invoice_date: Date.current - 3, expense_type: "merchandise")
  end

  def reconcile(document, cents, memo)
    tx = @account.transactions.create!(amount_cents: cents, date: Date.current, source: "manual",
                                       memo: memo, currency: "EUR")
    tx.reconcile_with!(document)
    tx
  end

  # ── Fiche de la pièce ────────────────────────────────────────────────────
  test "la fiche d'une dépense (cadre Turbo) rend ses mouvements ; hors cadre, elle redirige vers le tiroir React" do
    reconcile(@expense, -12_100, "VIREMENT DELBARD FACT 2026-114")
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    assert_select "[data-testid=expense-detail-modal]"
    assert_select "[data-testid=document-transaction]", 1
    assert_select "[data-testid=document-reconcile-badge]", text: I18n.t("administratio.filters.settled")
    assert_match "VIREMENT DELBARD FACT 2026-114", response.body
    # La date en petit calendrier (jour en grand), le compte avec son logo.
    assert_select "[data-testid=document-transaction] [data-testid=calendrier-date]", text: /#{Date.current.day}/
    assert_select "[data-testid=document-transaction] [data-testid=compte-logo][data-logo=initiales][aria-label=?]", "Compte courant"

    get administratio_expense_path(@expense)
    assert_redirected_to "/app/administration/expenses?record=#{@expense.id}"
  end

  test "la requête turbo-frame rend la fiche en modale" do
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    assert_select "turbo-frame#document_modal"
    assert_select "[data-testid=expense-detail-modal]"
    assert_select "[data-testid=expense-detail-page]", false
  end

  test "une pièce soldée en deux fois est marquée partiellement rapprochée" do
    reconcile(@expense, -5_000, "ACOMPTE 1")
    reconcile(@expense, -3_000, "ACOMPTE 2")
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=document-transaction]", 2
    assert_select "[data-testid=document-reconcile-badge]", text: I18n.t("administratio.filters.partially_reconciled")
    assert_select "[data-testid=document-reconciled-total]", text: /80,00 €.*121,00 €/
  end

  test "une pièce sans rapprochement affiche l'état vide et pas de badge" do
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=document-no-transaction]"
    assert_select "[data-testid=document-reconcile-badge]", false
  end

  # Isolation multi-hubs (ISC-204) : la fiche d'une pièce d'un autre hub est introuvable.
  test "la fiche d'une pièce d'un autre hub renvoie 404" do
    other = hubs(:catalunya)
    foreign = other.expenses.create!(name: "Pièce d'un autre hub", amount_excl_vat_euros: "10",
                                     vat_rate: "6", status: "processing", payment_type: "bank_transfer",
                                     invoice_date: Date.current, expense_type: "merchandise")
    get administratio_expense_path(foreign)
    assert_response :not_found
    assert_no_match(/#{foreign.name}/, response.body)
  end

  # ── Miroir recettes ──────────────────────────────────────────────────────
  test "la recette porte la même icône, la même fiche et la colonne TVA" do
    revenue = @hub.revenues.create!(name: "Formation Sol Vivant", amount_excl_vat_euros: "200",
                                    vat_rate: "0", status: "confirmed", payment_method: "bank_transfer",
                                    date: Date.current)
    reconcile(revenue, 20_000, "PAIEMENT INSCRIPTION SOL VIVANT")

    get administratio_revenue_path(revenue), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    assert_select "[data-testid=document-transaction]", 1
    assert_select "[data-testid=document-reconcile-badge]", text: I18n.t("administratio.filters.settled")
    assert_match "PAIEMENT INSCRIPTION SOL VIVANT", response.body

    assert_select "turbo-frame#document_modal"
    assert_select "[data-testid=revenue-detail-modal]"
  end

  # PR 4 — la fiche s'ouvre en panneau latéral ; le justificatif y est rendu dans
  # la fiche, ou une invitation à en ajouter un. La page pleine le met à gauche.
  test "la fiche d'une pièce justifiée affiche le document dans le panneau" do
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "dialog.tn-drawer[data-testid=expense-detail-modal]"
    assert_select "[data-testid=expense-detail-document]", false
    assert_select "[data-testid=fiche-sans-justificatif]"

    @expense.documents.attach(io: file_fixture("document.pdf").open, filename: "facture.pdf", content_type: "application/pdf")
    @expense.documents.attach(io: StringIO.new("x"), filename: "notes.txt", content_type: "text/plain")
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "dialog.tn-drawer[data-testid=expense-detail-modal]" do
      assert_select "[data-testid=expense-detail-document] iframe[data-testid=document-viewer-pdf][title=?]", "facture.pdf"
      assert_select "[data-testid=document-viewer-tab]", 2
      assert_select "[data-testid=document-viewer-piece][hidden]", 1 # la 2e pièce attend son onglet
      assert_select "[data-testid=expense-detail-name]", text: "Terreau bio 40L"
    end
  end
end
