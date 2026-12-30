require "test_helper"
require "vips"

# The logos of the organisations through the API (2026-12-30): the card's
# gestures (/my/contacts/:id/logo) and the batch (/contacto/contacts/logos).
class ApiOrganisationLogosTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "contacto") { |g| g.granted_by = @me }
    sign_in_as @me
    post switch_hub_path(@hub)
    @contact = @hub.contacts.create!(kind: "organisation", organisation_name: "Atelier Exemple", city: "Namur")
  end

  def json = JSON.parse(response.body)
  def picture = Vips::Image.black(90, 60).new_from_image([ 30, 90, 60 ]).draw_rect([ 240, 200, 40 ], 5, 5, 30, 30, fill: true).write_to_buffer(".png")

  def sent(bytes, content_type: "image/png")
    ApiDirectUpload.store!(bytes, user: @me, hub: @hub, filename: "logo.png", content_type: content_type).signed_id
  end

  test "choosing a picture, then removing it ; the list and the card show it" do
    put "/api/v1/my/contacts/#{@contact.id}/logo", params: { signed_id: sent(picture) }, headers: SAME_ORIGIN
    assert_response :success
    logo = json["logo_url"]
    assert_match %r{\A/rails/active_storage/}, logo
    get logo
    assert_response :success
    assert_equal "image/png", response.media_type

    person = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple")
    person.linked_organisations << @contact
    get "/api/v1/my/contacts", params: { type: "organisation", q: "Atelier Exemple" }
    line = json["contacts_liste"]["lignes"].sole
    assert_equal [ logo, "Namur", 1, nil ], line.values_at("logo_url", "ville", "personnes", "site")
    get "/api/v1/my/contacts/#{person.id}"
    assert_equal logo, json["contacts_fiche"]["contact"]["liees"]["contacts"].sole["logo_url"]

    delete "/api/v1/my/contacts/#{@contact.id}/logo", headers: SAME_ORIGIN
    assert_response :success
    assert_nil json["logo_url"]
    assert_equal "none", @contact.reload.logo_source
  end

  test "refusals: not a picture, no website, nothing found, a person, another hub, no lens" do
    put "/api/v1/my/contacts/#{@contact.id}/logo", params: { signed_id: sent("hello") }, headers: SAME_ORIGIN
    assert_equal "unreadable_image", json.dig("error", "code")
    post "/api/v1/my/contacts/#{@contact.id}/logo/search", headers: SAME_ORIGIN
    assert_equal "no_website", json.dig("error", "code")
    @contact.update!(website_url: "https://atelier.exemple.org")
    post "/api/v1/my/contacts/#{@contact.id}/logo/search", headers: SAME_ORIGIN
    assert_equal "logo_not_found", json.dig("error", "code")

    person = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple")
    elsewhere = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    [ person, elsewhere ].each do |contact|
      delete "/api/v1/my/contacts/#{contact.id}/logo", headers: SAME_ORIGIN
      assert_response :not_found
    end

    InterfaceGrant.where(user: @me, hub: @hub, interface: "contacto").destroy_all
    delete "/api/v1/my/contacts/#{@contact.id}/logo", headers: SAME_ORIGIN
    assert_response :forbidden
  end

  test "the form writes the website, the public API reads and writes it" do
    patch "/api/v1/my/contacts/#{@contact.id}", params: { contact: { website_url: "atelier.exemple.org" } }, headers: SAME_ORIGIN
    assert_response :success
    get "/api/v1/my/contacts/#{@contact.id}/modifier"
    assert_equal "https://atelier.exemple.org", json["contacts_formulaire"]["valeurs"]["website_url"]
    get "/api/v1/my/contacts/#{@contact.id}"
    assert_equal [ "https://atelier.exemple.org", true, nil ], json["contacts_fiche"]["contact"].values_at("site", "logo_cherchable", "logo_url")

    patch "/api/v1/contacto/contacts/#{@contact.id}", params: { contact: { website_url: "javascript:alert(1)" } }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    get "/api/v1/contacto/contacts/#{@contact.id}"
    assert_equal "https://atelier.exemple.org", json["website_url"]
  end

  test "the batch saves the websites and queues one search each" do
    other = @hub.contacts.create!(kind: "organisation", organisation_name: "Verger Exemple")
    elsewhere = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    assert_enqueued_jobs 2, only: OrganisationLogoJob do
      post "/api/v1/contacto/contacts/logos", as: :json, headers: SAME_ORIGIN, params: { items: [
        { contact_id: @contact.id, website_url: "atelier.exemple.org" },
        { contact_id: other.id, website_url: "verger.exemple.org", image_url: "https://verger.exemple.org/logo.png" }.except(:website_url),
        { contact_id: elsewhere.id, website_url: "ailleurs.exemple.org" }
      ] }
    end
    assert_response :accepted
    assert_equal({ "queued" => 2, "refused" => [ { "contact_id" => elsewhere.id, "error" => "not_found" } ] }, json)
    assert_equal "https://atelier.exemple.org", @contact.reload.website_url
    assert_nil elsewhere.reload.website_url
  end
end
