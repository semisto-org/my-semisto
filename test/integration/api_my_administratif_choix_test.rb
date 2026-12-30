require "test_helper"

# v2 : les listes cherchées des champs Client, Fournisseur et Projet
# d'Administratif (`/api/v1/my/administration/contacts` et `/projects`). Une liste
# de données dynamiques se cherche : l'écran demande ce que la personne tape,
# dans le hub courant seulement, et les projets viennent groupés par type comme
# le champ projet v1 de la ventilation.
class ApiMyAdministratifChoixTest < ActionDispatch::IntegrationTest
  CONTACTS = "/api/v1/my/administration/contacts".freeze
  PROJETS = "/api/v1/my/administration/projects".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  def projet(nom, kind = "circle", hub: @hub) = Project.create!(hub: hub, name: nom, kind: kind, creator: @user)

  test "sans le grant administratio : 403" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get CONTACTS, params: { q: "pé" }
    assert_response :forbidden
    get PROJETS
    assert_response :forbidden
    assert_no_difference -> { Contact.count } do
      post CONTACTS, params: { label: "Fournisseur Exemple" }, as: :json, headers: MEME_ORIGINE
    end
    assert_response :forbidden
  end

  test "créer un fournisseur à la volée : une organisation du hub courant, 422 si le nom est vide" do
    assert_difference -> { @hub.contacts.count }, 1 do
      assert_no_difference -> { hubs(:catalunya).contacts.count } do
        post CONTACTS, params: { label: "  Fournisseur   Exemple " }, as: :json, headers: MEME_ORIGINE
      end
    end
    assert_response :created
    cree = @hub.contacts.find(response.parsed_body.dig("contact", "cle"))
    assert_equal "organisation", cree.kind
    assert_equal "Fournisseur Exemple", response.parsed_body.dig("contact", "libelle")

    assert_no_difference -> { Contact.count } do
      post CONTACTS, params: { label: "  " }, as: :json, headers: MEME_ORIGINE
    end
    assert_response :unprocessable_entity
    assert_equal "invalid", response.parsed_body.dig("error", "code")
  end

  test "les contacts : ce que l'on tape, dans ce hub seulement, vingt au plus" do
    trouve = @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Exemple")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    ailleurs = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Pépinière Ailleurs")

    get CONTACTS, params: { q: "Pépin" }
    assert_response :success
    cles = response.parsed_body["contacts"].map { _1["cle"] }
    assert_includes cles, trouve.id.to_s
    assert_not_includes cles, ailleurs.id.to_s
    assert_equal [ "Pépinière Exemple" ], response.parsed_body["contacts"].map { _1["libelle"] } & [ "Pépinière Exemple", "Ferme Exemple" ]

    25.times { |i| @hub.contacts.create!(kind: "organisation", organisation_name: "Exemple #{i}") }
    get CONTACTS
    assert_equal Administratio::ChoixCherches::LIMITE, response.parsed_body["contacts"].size
  end

  test "les projets : groupés par type puis par nom, accents repliés ; ventilés d'un côté pour le filtre" do
    projet("École du sol", "academy")
    projet("Jardin Dupont", "design")
    ecole = projet("Écoles de la forêt comestible", "circle")
    projet("Ailleurs", "design", hub: hubs(:catalunya))

    get PROJETS, params: { q: "ecole" }
    assert_response :success
    groupes = response.parsed_body["groupes"]
    assert_equal [ "Formation", "Standard" ], groupes.map { _1["libelle"] }
    assert_equal [ ecole.id.to_s ], groupes.last["options"].map { _1["cle"] }

    get PROJETS
    noms = response.parsed_body["groupes"].flat_map { |g| g["options"].map { _1["libelle"] } }
    assert_includes noms, "Jardin Dupont"
    assert_not_includes noms, "Ailleurs"

    depense = @hub.expenses.create!(name: "Plants", supplier: "Pépinière Exemple", amount_excl_vat_euros: "12", vat_rate: "exempt",
                                    status: "planned", payment_type: "bank_transfer", invoice_date: Date.current, structure: Structure.default_for(@hub))
    depense.update!(allocations_attributes: [ { project_id: ecole.id, amount_euros: "12" } ])
    get PROJETS, params: { allocated: "depenses" }
    assert_equal [ ecole.id.to_s ], response.parsed_body["groupes"].flat_map { |g| g["options"].map { _1["cle"] } }
    get PROJETS, params: { allocated: "recettes" }
    assert_equal [], response.parsed_body["groupes"]
  end
end
