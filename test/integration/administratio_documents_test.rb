require "test_helper"

# #389 — plusieurs justificatifs par pièce : formulaire, liste, aperçu d'édition
# (avec sélecteur), suppression unitaire, et compat de l'API.
class AdministratioDocumentsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: users(:one), interface: "administratio", hub: @hub)
    @expense = @hub.expenses.create!(name: "Facture fournisseur", amount_excl_vat_euros: "100",
                                     vat_rate: "21", status: "paid")
  end

  def pdf(name)
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/document.pdf"), "application/pdf", original_filename: name)
  end

  def attach(record, name)
    record.documents.attach(io: StringIO.new("x"), filename: name, content_type: "application/pdf")
  end

  test "joindre plusieurs pièces à une dépense depuis le formulaire" do
    patch administratio_expense_path(@expense), params: { expense: {
      name: @expense.name, amount_excl_vat_euros: "100", vat_rate: "21", status: "paid",
      documents: [ pdf("facture.pdf"), pdf("preuve.pdf") ]
    } }
    assert_equal %w[facture.pdf preuve.pdf],
                 @expense.reload.documents.attachments.map { |a| a.filename.to_s }
  end

  test "supprimer une pièce individuellement laisse les autres" do
    attach(@expense, "a.pdf")
    attach(@expense, "b.pdf")
    target = @expense.reload.documents.attachments.find { |a| a.filename.to_s == "a.pdf" }

    delete document_administratio_expense_path(@expense, attachment_id: target.id)
    assert_redirected_to edit_administratio_expense_path(@expense)
    assert_equal [ "b.pdf" ], @expense.reload.documents.attachments.map { |a| a.filename.to_s }
  end

  test "les pièces attachées sont listées dans le formulaire d'édition" do
    attach(@expense, "facture.pdf")
    attach(@expense, "preuve.pdf")
    get edit_administratio_expense_path(@expense)
    assert_response :success
    assert_select "[data-testid=finance-document-item]", count: 2
    assert_select "[data-testid=remove-finance-document]", count: 2
  end

  test "l'aperçu montre la première pièce, avec un sélecteur dès qu'il y en a deux" do
    attach(@expense, "facture.pdf")
    get edit_administratio_expense_path(@expense)
    assert_response :success
    assert_select "[data-testid=expense-document-preview]"
    assert_select "[data-testid=document-preview-switcher]", count: 0 # une seule pièce

    attach(@expense, "preuve.pdf")
    get edit_administratio_expense_path(@expense)
    assert_select "[data-testid=document-preview-switcher]"
    assert_select "[data-testid=document-preview-tab]", count: 2
    assert_match "facture.pdf", response.body # première pièce prévisualisée par défaut
  end

  test "le sélecteur d'aperçu bascule sur la pièce demandée" do
    attach(@expense, "facture.pdf")
    attach(@expense, "preuve.pdf")
    second = @expense.reload.documents.attachments.last

    get edit_administratio_expense_path(@expense, preview: second.id)
    assert_response :success
    assert_select "[data-testid=expense-document-preview]", /preuve\.pdf/
  end

  test "en modifiant une recette, le justificatif joint s'affiche à côté du formulaire" do
    revenue = @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "100", vat_rate: "0", status: "confirmed")
    get edit_administratio_revenue_path(revenue)
    assert_select "[data-testid=revenue-document-preview]", false # rien de joint : formulaire seul

    attach(revenue, "facture.pdf")
    attach(revenue, "bon.pdf")
    second = revenue.reload.documents.attachments.last
    get edit_administratio_revenue_path(revenue)
    assert_select "[data-testid=revenue-document-preview]", /facture\.pdf/
    assert_select "[data-testid=revenue-document-preview] iframe"
    assert_select "[data-testid=document-preview-tab]", count: 2
    get edit_administratio_revenue_path(revenue, preview: second.id)
    assert_select "[data-testid=revenue-document-preview]", /bon\.pdf/
  end

  test "l'icône de la liste est verte dès qu'il y a au moins une pièce" do
    get administratio_expenses_path
    assert_select "[data-testid=expense-document-no]", minimum: 1

    attach(@expense, "facture.pdf")
    attach(@expense, "preuve.pdf")
    get administratio_expenses_path
    assert_select "[data-testid=expense-document-yes]"
    assert_select "[data-testid=expense-document-count]", text: "2"
  end

  test "une recette porte aussi plusieurs pièces jointes" do
    revenue = @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "100",
                                    vat_rate: "6", status: "received")
    patch administratio_revenue_path(revenue), params: { revenue: {
      name: revenue.name, amount_excl_vat_euros: "100", vat_rate: "6", status: "received",
      documents: [ pdf("facture.pdf"), pdf("avoir.pdf") ]
    } }
    assert_equal 2, revenue.reload.documents.attachments.size

    target = revenue.documents.attachments.first
    delete document_administratio_revenue_path(revenue, attachment_id: target.id)
    assert_equal 1, revenue.reload.documents.attachments.size
  end

  test "le contrôle TVA « sans justificatif » ne compte que les dépenses à zéro pièce" do
    attach(@expense, "facture.pdf")
    sans_piece = @hub.expenses.create!(name: "Sans pièce", amount_excl_vat_euros: "50",
                                       vat_rate: "21", status: "paid", invoice_date: Date.current)
    @expense.update!(invoice_date: Date.current)

    quarter = VatReturn.quarters_for(@hub).first
    checks = VatReturn.new(@hub, quarter).completeness_checks
    missing = checks.find { |c| c[:key] == :missing_documents }
    assert_includes missing[:items], sans_piece
    assert_not_includes missing[:items], @expense
  end
end
