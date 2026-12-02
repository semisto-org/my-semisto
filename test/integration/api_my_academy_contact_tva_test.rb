require "test_helper"

# v2 : le n° de TVA remplit la fiche d'un contact Academy
# (`GET /api/v1/my/academy/contacts/tva?numero=…`), jumeau de la porte v1
# `/vat_lookup` (`VatLookupsController`) : VIES pour le nom et l'adresse du
# siège, Recommand pour Peppol. La garde est celle des formulaires de contact
# de l'Academy : le grant `academio`.
class ApiMyAcademyContactTvaTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  teardown { ViesClient.default_http = VIES_SILENT }

  test "un n° de TVA rend le nom, l'adresse du siège et ce qu'on sait de Peppol" do
    ViesClient.default_http = ->(_uri) { [ 200, { isValid: true, name: "Exemple SRL", address: "Rue Exemple 1\n5000 Namur" }.to_json ] }
    get "/api/v1/my/academy/contacts/tva", params: { numero: "BE 0790.631.657" }
    assert_response :success
    assert_equal({ "vat_number" => "BE0790631657", "found" => true, "name" => "Exemple SRL", "street" => "Rue Exemple 1",
                   "postal_code" => "5000", "city" => "Namur", "country" => "BE", "peppol" => nil, "peppol_address" => nil },
                 response.parsed_body.fetch("vat_lookup"))
  end

  test "VIES muet : found nil, rien d'inventé" do
    get "/api/v1/my/academy/contacts/tva", params: { numero: "BE0790631657" }
    assert_response :success
    assert_nil response.parsed_body.dig("vat_lookup", "found")
    assert_nil response.parsed_body.dig("vat_lookup", "name")
  end

  test "un numéro faux : 422 nommé" do
    get "/api/v1/my/academy/contacts/tva", params: { numero: "BE0790631658" }
    assert_response :unprocessable_content
    assert_equal "invalid_vat_number", response.parsed_body.dig("error", "code")
  end

  test "sans le grant academio : 403" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/contacts/tva", params: { numero: "BE0790631657" }
    assert_response :forbidden
  end

  test "au-delà de 30 recherches par minute : 429 nommé" do
    VatLookup::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    30.times do
      get "/api/v1/my/academy/contacts/tva", params: { numero: "BE0790631657" }
      assert_response :success
    end
    get "/api/v1/my/academy/contacts/tva", params: { numero: "BE0790631657" }
    assert_response :too_many_requests
    assert_equal "rate_limited", response.parsed_body.dig("error", "code")
  ensure
    VatLookup::Cadence.backend = nil
  end
end
