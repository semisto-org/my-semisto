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
    without_record = @hub.expenses.create!(name: "Sans pièce", amount_excl_vat_euros: "50",
                                       vat_rate: "21", status: "paid", invoice_date: Date.current)
    @expense.update!(invoice_date: Date.current)

    quarter = VatReturn.quarters_for(@hub).first
    checks = VatReturn.new(@hub, quarter).completeness_checks
    missing = checks.find { |c| c[:key] == :missing_documents }
    assert_includes missing[:items], without_record
    assert_not_includes missing[:items], @expense
  end
end
