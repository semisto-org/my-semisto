require "test_helper"

# v2 : le n° de TVA remplit la fiche client d'une facture
# (`GET /api/v1/my/administration/vat-registry?number=…`), jumeau de la porte v1
# `/vat_lookup` (`VatLookupsController`) lu avec la SEULE lentille
# administratio : la modale « client de la facture » de la v1 n'ouvrait pas
# Contacts, l'écran React n'a donc pas à l'exiger. Même réponse que le point
# d'Academy et de Contacts ; données publiques, rien du hub n'y entre.
class ApiMyAdministratifRegistreTvaTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "administratio") { |g| g.granted_by = @moi }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  teardown { ViesClient.default_http = VIES_SILENT }

  test "un n° de TVA rend le nom, l'adresse du siège et ce qu'on sait de Peppol, avec la seule lentille administratio" do
    ViesClient.default_http = ->(_uri) { [ 200, { isValid: true, name: "Exemple SRL", address: "Rue Exemple 1\n5000 Namur" }.to_json ] }
    get "/api/v1/my/administration/vat-registry", params: { number: "BE 0790.631.657" }
    assert_response :success
    assert_equal({ "vat_number" => "BE0790631657", "found" => true, "name" => "Exemple SRL", "street" => "Rue Exemple 1",
                   "postal_code" => "5000", "city" => "Namur", "country" => "BE", "peppol" => nil, "peppol_address" => nil },
                 response.parsed_body.fetch("vat_lookup"))
  end

  test "VIES muet : found nil, rien d'inventé" do
    get "/api/v1/my/administration/vat-registry", params: { number: "BE0790631657" }
    assert_response :success
    assert_nil response.parsed_body.dig("vat_lookup", "found")
    assert_nil response.parsed_body.dig("vat_lookup", "name")
  end

  test "un numéro faux : 422 nommé" do
    get "/api/v1/my/administration/vat-registry", params: { number: "BE0790631658" }
    assert_response :unprocessable_content
    assert_equal "invalid_vat_number", response.parsed_body.dig("error", "code")
  end

  test "sans le grant administratio : 403, même avec les grants contacto et academio" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "administratio").delete_all
    %w[contacto academio].each { |i| InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: i) { |g| g.granted_by = @moi } }
    get "/api/v1/my/administration/vat-registry", params: { number: "BE0790631657" }
    assert_response :forbidden
  end

  test "sans connexion : refusé" do
    delete session_path
    get "/api/v1/my/administration/vat-registry", params: { number: "BE0790631657" }
    assert_includes [ 401, 403 ], response.status
  end

  test "au-delà de 30 recherches par minute : 429 nommé" do
    VatLookup::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    30.times do
      get "/api/v1/my/administration/vat-registry", params: { number: "BE0790631657" }
      assert_response :success
    end
    get "/api/v1/my/administration/vat-registry", params: { number: "BE0790631657" }
    assert_response :too_many_requests
    assert_equal "rate_limited", response.parsed_body.dig("error", "code")
  ensure
    VatLookup::Cadence.backend = nil
  end
end
