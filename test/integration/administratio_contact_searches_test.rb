require "test_helper"

# #390 — recherche de contact (typeahead) + création à la volée depuis les
# formulaires finances. L'isolation par hub est le point critique : cet endpoint
# renvoie des contacts, il ne doit JAMAIS laisser filtrer ceux d'un autre hub.
class AdministratioContactSearchesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @other_hub = Hub.where.not(id: @hub.id).first || Hub.create!(name: "Autre", slug: "autre-cs")
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: users(:one), interface: "administratio", hub: @hub)

    @verger = @hub.contacts.create!(kind: "organisation", organisation_name: "SPRL Verger des Saveurs")
    @dupont = @hub.contacts.create!(kind: "person", first_name: "Marie", last_name: "Dupont")
  end

  def search(query)
    get administratio_contact_searches_path(q: query), headers: { "Accept" => "application/json" }
    JSON.parse(response.body)["contacts"]
  end

  test "la recherche filtre sur l'organisation, le nom et le prénom" do
    assert_equal [ @verger.id ], search("verger").map { |c| c["id"] }
    assert_equal [ @dupont.id ], search("dupont").map { |c| c["id"] }
    assert_equal [ @dupont.id ], search("marie").map { |c| c["id"] }
  end

  test "une requête trop courte ne renvoie rien" do
    assert_empty search("v")
    assert_empty search("")
  end

  test "le résultat porte le libellé d'affichage du contact" do
    result = search("verger").first
    assert_equal "SPRL Verger des Saveurs", result["label"]
    assert_equal "organisation", result["kind"]
  end

  test "ISOLATION HUB : aucun contact d'un autre hub ne remonte" do
    @other_hub.contacts.create!(kind: "organisation", organisation_name: "Verger d'un autre hub")
    labels = search("verger").map { |c| c["label"] }
    assert_equal [ "SPRL Verger des Saveurs" ], labels
  end

  test "créer un contact à la volée le crée dans le hub COURANT" do
    assert_difference -> { @hub.contacts.count }, 1 do
      post administratio_contact_searches_path, params: { label: "Pépinière du Bois" },
           headers: { "Accept" => "application/json" }
    end
    assert_response :created
    contact = @hub.contacts.order(:id).last
    assert_equal "Pépinière du Bois", contact.organisation_name
    assert_equal "organisation", contact.kind
    assert_equal contact.id, JSON.parse(response.body)["contact"]["id"]
    assert_equal 0, @other_hub.contacts.where(organisation_name: "Pépinière du Bois").count
  end

  test "le contact créé à la volée entre dans la spine (Recording)" do
    post administratio_contact_searches_path, params: { label: "Ferme du Chêne" },
         headers: { "Accept" => "application/json" }
    contact = @hub.contacts.find_by(organisation_name: "Ferme du Chêne")
    assert_not_nil contact.recording, "le Contact est un recordable : il doit porter son Recording"
  end

  test "un libellé vide est refusé" do
    assert_no_difference -> { @hub.contacts.count } do
      post administratio_contact_searches_path, params: { label: "   " },
           headers: { "Accept" => "application/json" }
    end
    assert_response :unprocessable_entity
  end

  test "l'endpoint est fermé sans le grant administratio" do
    InterfaceGrant.where(user: users(:one), interface: "administratio", hub: @hub).destroy_all
    get administratio_contact_searches_path(q: "verger"), headers: { "Accept" => "application/json" }
    assert_not_equal 200, response.status
  end

  test "sans JS le select d'origine reste rendu et fonctionnel" do
    get new_administratio_expense_path
    assert_response :success
    # Le <select> est toujours dans le DOM (le Stimulus ne fait que le masquer).
    assert_select "select[name='expense[supplier_contact_id]'][data-contact-picker-target=select]"
    assert_select "select[name='expense[supplier_contact_id]'] option", text: "SPRL Verger des Saveurs"
    # …et il pilote toujours l'écriture.
    post administratio_expenses_path, params: { expense: {
      name: "Achat", amount_excl_vat_euros: "10", vat_rate: "21", status: "paid",
      supplier_contact_id: @verger.id
    } }
    assert_equal @verger.id, @hub.expenses.order(:id).last.supplier_contact_id
  end

  test "le sélecteur de client est aussi en place sur les recettes" do
    get new_administratio_revenue_path
    assert_response :success
    assert_select "select[name='revenue[contact_id]'][data-contact-picker-target=select]"
    assert_select "[data-testid=contact-picker-input]"
  end
end
