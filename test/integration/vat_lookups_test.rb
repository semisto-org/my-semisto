require "test_helper"

# 2026-10-28 — la porte JSON du remplissage par n° de TVA (`vat_lookup_controller.js`).
class VatLookupsTest < ActionDispatch::IntegrationTest
  teardown { ClientLives.default_http = SILENT_LIVES }

  test "un n° de TVA rend le nom, l'adresse du siège et ce qu'on sait de Peppol" do
    sign_in_as users(:one)
    ClientLives.default_http = ->(_uri) { [ 200, { isValid: true, name: "ASBL Semisto", address: "Fonds d' Ahinvaux 1\n5530 Yvoir" }.to_json ] }

    get vat_lookup_path(vat: "BE 0790.631.657")
    assert_response :success
    data = response.parsed_body
    assert_equal({ "vat_number" => "BE0790631657", "found" => true, "name" => "ASBL Semisto", "street" => "Fonds d' Ahinvaux 1",
                   "postal_code" => "5530", "city" => "Yvoir", "country" => "BE", "peppol" => nil, "peppol_address" => nil }, data)
  end

  test "VIES muet : la réponse le dit (found nil) au lieu d'inventer" do
    sign_in_as users(:one)
    get vat_lookup_path(vat: "BE0790631657")
    assert_response :success
    assert_nil response.parsed_body["found"]
  end

  test "un numéro faux est refusé, et il faut être connecté" do
    sign_in_as users(:one)
    get vat_lookup_path(vat: "BE0790631658")
    assert_response :unprocessable_entity

    reset!
    get vat_lookup_path(vat: "BE0790631657")
    assert_response :redirect
  end
end
