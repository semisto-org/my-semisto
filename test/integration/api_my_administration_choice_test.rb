require "test_helper"

# v2 : les listes cherchées des champs Client, Fournisseur et Projet
# d'Administratif (`/api/v1/my/administration/contacts` et `/projects`). Une liste
# de données dynamiques se cherche : l'écran demande ce que la personne tape,
# dans le hub courant seulement, et les projets viennent groupés par type comme
# le champ projet v1 de la ventilation.
class ApiMyAdministrationChoiceTest < ActionDispatch::IntegrationTest
  CONTACTS = "/api/v1/my/administration/contacts".freeze
  PROJECTS = "/api/v1/my/administration/projects".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  def projet(name, kind = "circle", hub: @hub) = Project.create!(hub: hub, name: name, kind: kind, creator: @user)

  test "sans le grant administratio : 403" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get CONTACTS, params: { q: "pé" }
    assert_response :forbidden
    get PROJECTS
    assert_response :forbidden
    assert_no_difference -> { Contact.count } do
      post CONTACTS, params: { label: "Fournisseur Exemple" }, as: :json, headers: SAME_ORIGIN
    end
    assert_response :forbidden
  end

  test "créer un fournisseur à la volée : une organisation du hub courant, 422 si le nom est vide" do
    assert_difference -> { @hub.contacts.count }, 1 do
      assert_no_difference -> { hubs(:catalunya).contacts.count } do
        post CONTACTS, params: { label: "  Fournisseur   Exemple " }, as: :json, headers: SAME_ORIGIN
      end
    end
    assert_response :created
    created = @hub.contacts.find(response.parsed_body.dig("contact", "cle"))
    assert_equal "organisation", created.kind
    assert_equal "Fournisseur Exemple", response.parsed_body.dig("contact", "libelle")

    assert_no_difference -> { Contact.count } do
      post CONTACTS, params: { label: "  " }, as: :json, headers: SAME_ORIGIN
    end
    assert_response :unprocessable_entity
    assert_equal "invalid", response.parsed_body.dig("error", "code")
  end

  test "les contacts : ce que l'on tape, dans ce hub seulement, vingt au plus" do
    found = @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Exemple")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    elsewhere = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Pépinière Ailleurs")

    get CONTACTS, params: { q: "Pépin" }
    assert_response :success
    keys = response.parsed_body["contacts"].map { _1["cle"] }
    assert_includes keys, found.id.to_s
    assert_not_includes keys, elsewhere.id.to_s
    assert_equal [ "Pépinière Exemple" ], response.parsed_body["contacts"].map { _1["libelle"] } & [ "Pépinière Exemple", "Ferme Exemple" ]

    25.times { |i| @hub.contacts.create!(kind: "organisation", organisation_name: "Exemple #{i}") }
    get CONTACTS
    assert_equal Administratio::SearchedChoices::LIMIT, response.parsed_body["contacts"].size
  end

  test "les projets : groupés par type puis par nom, accents repliés ; ventilés d'un côté pour le filtre" do
    projet("École du sol", "academy")
    projet("Jardin Dupont", "design")
    school = projet("Écoles de la forêt comestible", "circle")
    projet("Ailleurs", "design", hub: hubs(:catalunya))

    get PROJECTS, params: { q: "ecole" }
    assert_response :success
    groups = response.parsed_body["groupes"]
    assert_equal [ "Formation", "Standard" ], groups.map { _1["libelle"] }
    assert_equal [ school.id.to_s ], groups.last["options"].map { _1["cle"] }

    get PROJECTS
    names = response.parsed_body["groupes"].flat_map { |g| g["options"].map { _1["libelle"] } }
    assert_includes names, "Jardin Dupont"
    assert_not_includes names, "Ailleurs"

    expense = @hub.expenses.create!(name: "Plants", supplier: "Pépinière Exemple", amount_excl_vat_euros: "12", vat_rate: "exempt",
                                    status: "planned", payment_type: "bank_transfer", invoice_date: Date.current, structure: Structure.default_for(@hub))
    expense.update!(allocations_attributes: [ { project_id: school.id, amount_euros: "12" } ])
    get PROJECTS, params: { allocated: "depenses" }
    assert_equal [ school.id.to_s ], response.parsed_body["groupes"].flat_map { |g| g["options"].map { _1["cle"] } }
    get PROJECTS, params: { allocated: "recettes" }
    assert_equal [], response.parsed_body["groupes"]
  end
end
