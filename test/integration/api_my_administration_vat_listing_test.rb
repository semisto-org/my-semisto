require "test_helper"

# v2 : le listing annuel des clients assujettis d'Administratif
# (`GET /api/v1/my/administration/vat/listing`) pour l'écran React
# `/app/administration/vat/listing`. Mêmes clients, mêmes seuils que la v1 et que l'API
# `/administratio/vat/listing` (`ClientListing`) ; la garde est celle de la lentille
# administratio ; rien d'un autre hub ; lecture seule. Le fichier XML reste un fichier.
class ApiMyAdministrationVatListingTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/vat/listing".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = structures(:semisto_asbl)
    @structure.update!(address: "Rue du Bocage 12\n5530 Yvoir")
    @municipality = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune d'Essai", vat_number: "BE0412345614")
    @asso = @hub.contacts.create!(kind: "organisation", organisation_name: "Asso sans numéro")
    [ @municipality, @asso ].each do |contact|
      @hub.revenues.create!(name: "Prestation", amount_excl_vat_euros: "1000", vat_rate: "21", status: "received",
                            date: Date.new(2025, 6, 10), contact: contact, structure: @structure)
    end
  end

  def read(params = {})
    get URL, params: { structure_id: @structure.id }.merge(params)
    assert_response :success
    response.parsed_body["tva_listing"]
  end

  test "sans la lentille administratio : 403, et rien n'est lu" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL, params: { structure_id: @structure.id, year: 2025 }
    assert_response :forbidden
    assert_equal "insufficient_scope", response.parsed_body.dig("error", "code")
  end

  test "les clients à déclarer, ce qui manque, les années et le cadre de l'écran" do
    l = read(annee: 2025)
    assert_equal 2025, l["year"]
    assert_equal [ "BE0412345614" ], l["clients"].map { _1["vat_number"] }
    assert_equal 100_000, l["clients"].first["turnover_cents"]
    assert_equal [ "Asso sans numéro" ], l["missing"].map { _1["label"] }
    assert_equal @asso.id, l["missing"].first["contact_id"]
    assert_includes l["years"], 2025
    assert_equal({ "id" => @structure.id, "nom" => @structure.name }, l["structure"])
    assert l["contexte"].key?("structures")
    assert l["barre"].key?("groupes")
    assert_equal "2026-03-31", l["due_on"]
  end

  test "prêt, le fichier est une adresse de l'API ; sinon ce qui l'empêche est dit en français" do
    l = read(annee: 2025)
    assert_equal true, l["ready"]
    assert_equal "/api/v1/administratio/vat/listing/xml?structure_id=#{@structure.id}&year=2025", l["fichier"]
    assert_empty l["blocages"]

    @structure.update!(enterprise_number: "")
    l = read(annee: 2025)
    assert_equal false, l["ready"]
    assert_equal l["blockers"].size, l["blocages"].size
    assert l["blocages"].all? { |m| m.present? && m !~ /\A[a-z_]+\z/ }, "un blocage se lit, il ne se code pas"
    assert_nil l["fichier"]
  end

  test "une année sans client est un listing néant, sans erreur" do
    l = read(annee: 2024)
    assert_equal true, l["nihil"]
    assert_empty l["clients"]
  end

  test "l'année par défaut est celle qu'on dépose avant le 31 mars" do
    assert_equal ClientListing.default_year, read["year"]
  end

  test "une structure d'un autre hub ne fuit pas : la structure par défaut du hub la remplace" do
    elsewhere = hubs(:catalunya).structures.create!(name: "Ailleurs ASBL")
    l = read(structure_id: elsewhere.id, annee: 2025)
    assert_not_equal elsewhere.id, l.dig("structure", "id")
    assert_not_includes response.body, "Ailleurs ASBL"
  end

  test "lecture seule : aucune écriture sur cette adresse" do
    post URL, params: { structure_id: @structure.id }, headers: { "Origin" => "http://www.example.com" }
    assert_includes [ 404, 405 ], response.status
  end

  test "la route est publiée dans l'OpenAPI" do
    get "/api/v1/openapi.json"
    assert response.parsed_body["paths"].dig("/my/administration/vat/listing", "get")
  end
end
