require "test_helper"

# 2026-11-01 (Michael) — modifier une recette ou une dépense DANS le panneau
# latéral (Administratio::DrawerEditing) : le formulaire s'ouvre dans la frame
# `document_modal`, s'y enregistre, et la réponse redessine la rangée du
# tableau et ramène le panneau à la fiche à jour.
class AdministratioDrawerEditingTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze
  STREAM = FRAME.merge("Accept" => "text/vnd.turbo-stream.html, text/html").freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @semisto = structures(:semisto_asbl)
    @jardin = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
  end

  def depense(**attrs)
    @hub.expenses.create!({ name: "Achat", amount_excl_vat_euros: "100", vat_rate: "21", status: "processing",
                            payment_type: "bank_transfer", invoice_date: Date.current, structure: @semisto }.merge(attrs))
  end

  def recette(**attrs)
    @hub.revenues.create!({ name: "Formation", amount_excl_vat_euros: "100", vat_rate: "21", status: "confirmed",
                            payment_method: "bank_transfer", date: Date.current, structure: @semisto }.merge(attrs))
  end

  test "la fiche dans le panneau ouvre « Modifier » dans le panneau" do
    ex = depense
    get administratio_expense_path(ex), headers: FRAME
    assert_select "a[data-testid=expense-detail-edit][data-turbo-frame=document_modal][href=?]", edit_administratio_expense_path(ex)
    assert_select "a[data-testid=expense-detail-edit][target]", count: 0

    # En page pleine, le lien reste une navigation de page.
    get administratio_expense_path(ex)
    assert_select "a[data-testid=expense-detail-edit][data-turbo-frame=_top]"
  end

  test "le formulaire d'une dépense s'ouvre dans le panneau, la page pleine reste" do
    ex = depense
    get edit_administratio_expense_path(ex), headers: FRAME
    assert_response :success
    assert_select "turbo-frame#document_modal dialog.tn-drawer[data-testid=expense-edit-drawer]" do
      assert_select "h2#expense-edit-title", text: I18n.t("administratio.expenses.edit_title")
      assert_select "a[data-testid=drawer-form-back][href=?]", administratio_expense_path(ex)
      assert_select "[data-controller~=drawer-form] form[data-testid=expense-form]"
      assert_select "a[data-testid=expense-cancel][href=?]", administratio_expense_path(ex)
    end
    assert_select "h1", count: 0

    get edit_administratio_expense_path(ex)
    assert_select "h1", text: I18n.t("administratio.expenses.edit_title")
    assert_select "dialog.tn-drawer", count: 0
    assert_select "a[data-testid=expense-cancel][href=?]", administratio_expenses_path
  end

  test "enregistrée depuis le panneau : la rangée et la fiche se redessinent" do
    ex = depense
    patch administratio_expense_path(ex), headers: STREAM, params: {
      expense: { name: "Achat de plants", amount_excl_vat_euros: "200", vat_rate: "6",
                 allocations_attributes: { "0" => { project_id: @jardin.id, amount_euros: "200" } } }
    }
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    ex.reload
    assert_equal "Achat de plants", ex.name
    assert_equal 21_200, ex.total_incl_vat_cents
    assert_equal [ @jardin.id ], ex.allocations.map(&:project_id)

    assert_select "turbo-stream[action=replace][target=?]", "rangee_expense_#{ex.id}" do
      assert_select "template tr[aria-current=true]", text: /Achat de plants/
    end
    assert_select "turbo-stream[action=replace][target=document_modal]" do
      assert_select "template [data-testid=expense-detail-modal]"
      assert_select "template [data-testid=drawer-saved]"
      assert_select "template [data-testid=expense-detail-ttc]", text: /212,00/
    end
    assert_select "turbo-stream[action=update][target=liste-annonce]", text: /#{I18n.t("administratio.drawer.saved")}/
  end

  test "plusieurs taux depuis le panneau : les lignes font foi" do
    ex = depense
    patch administratio_expense_path(ex), headers: STREAM, params: {
      expense: { lines_attributes: { "0" => { label: "Plants", amount_euros: "100", vat_rate: "6" },
                                     "1" => { label: "Outils", amount_euros: "50", vat_rate: "21" } } }
    }
    assert_response :success
    ex.reload
    assert ex.multi_rate?
    assert_equal 15_000, ex.amount_excl_vat_cents
  end

  test "refusée dans le panneau : le formulaire y revient avec ses erreurs" do
    ex = depense
    patch administratio_expense_path(ex), headers: FRAME, params: { expense: { name: "" } }
    assert_response :unprocessable_entity
    assert_select "turbo-frame#document_modal [data-testid=expense-edit-drawer] form[data-testid=expense-form] .bg-danger-50"
    assert_equal "Achat", ex.reload.name
  end

  test "sans le panneau, l'enregistrement revient à la liste comme avant" do
    ex = depense
    patch administratio_expense_path(ex), params: { expense: { name: "Autre" } }
    assert_redirected_to administratio_expenses_path
  end

  test "la rangée de la fiche fournisseur garde sa variante" do
    ex = depense
    patch administratio_expense_path(ex), headers: STREAM, params: { sans_fournisseur: "1", expense: { name: "Bis" } }
    assert_select "turbo-stream[target=?] template tr[data-drawer-params]", "rangee_expense_#{ex.id}"
  end

  test "une recette se modifie dans le panneau, justificatif compris" do
    rev = recette
    rev.documents.attach(io: StringIO.new("%PDF-1.4"), filename: "facture.pdf", content_type: "application/pdf")
    get edit_administratio_revenue_path(rev), headers: FRAME
    assert_select "[data-testid=revenue-edit-drawer]" do
      assert_select "[data-testid=revenue-edit-justificatif]"
      assert_select "a[data-testid=remove-finance-document][data-turbo-frame=document_modal]"
    end

    patch administratio_revenue_path(rev), headers: STREAM, params: {
      revenue: { name: "Formation taille", documents: [ fixture_file_upload("document.pdf", "application/pdf") ] }
    }
    assert_response :success
    assert_equal "Formation taille", rev.reload.name
    assert_equal 2, rev.documents.count
    assert_select "turbo-stream[action=replace][target=?]", "rangee_revenue_#{rev.id}"
    assert_select "turbo-stream[action=replace][target=document_modal] template [data-testid=revenue-detail-modal]"
  end

  test "la rangée ouvre le formulaire dans le panneau" do
    depense
    get administratio_expenses_path(filtres: "aucun")
    assert_select "a[data-testid=edit-expense][data-turbo-frame=document_modal]"
  end
end
