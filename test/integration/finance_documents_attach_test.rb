require "test_helper"

# #389 régression (2026-07-23) : les justificatifs s'AJOUTENT — un nouvel upload
# ne doit jamais remplacer les pièces existantes, et une erreur de validation ne
# doit jamais les faire disparaître.
class FinanceDocumentsAttachTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one); @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    post session_path, params: { email_address: @user.email_address, password: "password" }
    post switch_hub_path(@hub)
    @project = @hub.projects.create!(name: "P", kind: "circle", creator: @user, status: "active")
    @expense = @hub.expenses.create!(name: "Avec pièce", amount_excl_vat_euros: "100", vat_rate: "21", status: "paid")
    @expense.documents.attach(io: File.open(Rails.root.join("test/fixtures/files/document.pdf")),
                              filename: "facture.pdf", content_type: "application/pdf")
  end

  test "un nouvel upload S'AJOUTE aux pièces existantes" do
    patch "/administratio/expenses/#{@expense.id}", params: { expense: {
      name: "OK", amount_excl_vat_euros: "100", vat_rate: "21", status: "paid",
      documents: [ fixture_file_upload("avatar.png", "image/png") ]
    } }
    assert_response :redirect
    names = @expense.reload.documents.attachments.map { |a| a.filename.to_s }.sort
    assert_equal %w[avatar.png facture.pdf], names
  end

  test "erreur de validation avec upload : la pièce existante survit" do
    patch "/administratio/expenses/#{@expense.id}", params: { expense: {
      name: "KO", amount_excl_vat_euros: "100", vat_rate: "21", status: "paid",
      documents: [ fixture_file_upload("avatar.png", "image/png") ],
      allocations_attributes: { "0" => { project_id: @project.id, amount_euros: "999" } }
    } }
    assert_response :unprocessable_content
    assert_includes response.body, "facture.pdf" # la liste re-rendue montre la pièce
    assert_equal [ "facture.pdf" ], @expense.reload.documents.attachments.map { |a| a.filename.to_s }
  end
end
