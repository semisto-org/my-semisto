require "test_helper"

# 2026-10-29, les gestes v1 et l'API du message des factures envoyées par e-mail (l'écran est en React :
# ses règles de lecture, d'aperçu et d'héritage se prouvent dans `api_my_administration_invoices_test.rb`).
class AdministratioInvoiceEmailsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = structures(:semisto_asbl)
    @structure.update!(iban: "BE68 5390 0754 7034", next_invoice_number: 39)
    @pole = @hub.poles.create!(label: "Design Lab", enabled: true)
  end

  def bearer
    token = ApiToken.create!(user: @user, hub: @hub, name: "emails-#{SecureRandom.hex(3)}", scopes: %w[administratio])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "écrire un message de pôle depuis la v1 le crée, revenir au défaut le supprime (les deux gestes redirigent vers l'écran React)" do
    patch administratio_invoice_email_path(@structure, @pole),
          params: { invoice_email_template: { subject: "Votre plan {numero}", body: "<p>Bonjour {client}</p>" } }
    assert_redirected_to administratio_edit_invoice_email_path(@structure, @pole)
    template = @hub.invoice_email_templates.find_by!(structure: @structure, pole: @pole)
    assert_equal "Votre plan {numero}", template.subject

    delete administratio_invoice_email_path(@structure, @pole)
    assert_redirected_to administratio_invoice_emails_path
    refute InvoiceEmailTemplate.exists?(template.id)
  end

  test "l'API lit, écrit et supprime un message, et refuse une structure d'un autre hub" do
    headers = bearer
    put "/api/v1/administratio/invoice_email_templates", headers: headers, as: :json,
        params: { structure_id: @structure.id, pole_id: @pole.id, subject: "Plan {numero}", body: "<p>Bonjour</p>" }
    assert_response :success
    assert_equal "Plan {numero}", response.parsed_body.dig("invoice_email_template", "subject")

    get "/api/v1/administratio/invoice_email_templates", headers: headers
    assert_response :success
    assert_includes response.parsed_body["variables"], "paiement"
    assert_equal 1, response.parsed_body["invoice_email_templates"].size

    delete "/api/v1/administratio/invoice_email_templates", headers: headers, as: :json, params: { structure_id: @structure.id, pole_id: @pole.id }
    assert_response :no_content
    assert_empty @hub.invoice_email_templates

    put "/api/v1/administratio/invoice_email_templates", headers: headers, as: :json,
        params: { structure_id: structures(:catalunya_default).id, subject: "X" }
    assert_response :not_found
  end
end
