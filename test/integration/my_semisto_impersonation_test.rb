require "test_helper"

# ISC-210.3 — prise d'identité admin « Ouvrir My Semisto en tant que … » depuis la
# fiche contact Contacto. Jeton d'impersonation (5 min, purpose dédié), réservé aux
# ADMINS du hub, 422 si le contact n'a ni e-mail ni membre relié, et un Event tracé
# (spine Recording#record_event!) avec l'admin comme acteur.
class MySemistoImpersonationTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @admin = users(:one) # admin de ses hubs
    @hub   = @admin.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @admin, interface: "contacto", hub: @hub)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  test "un admin obtient un jeton d'impersonation 5 min qui connecte le membre au portail" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                    email: "lea@example.com", member: members(:one_member))
    sign_in_as @admin

    assert_difference -> { Event.where(action: "my_semisto.impersonated").count }, 1 do
      post impersonate_contacto_contact_path(contact)
    end
    assert_response :redirect

    event = Event.where(action: "my_semisto.impersonated").last
    assert_equal @admin, event.actor

    token = Rack::Utils.parse_query(URI(response.location).query)["token"]
    assert token.present?, "l'URL verify doit porter un jeton"

    # Le jeton connecte le membre relié dans les 5 minutes…
    get "/my/auth/verify", params: { token: token }
    assert_redirected_to "/my"

    # …puis expire au-delà de 5 minutes.
    travel 6.minutes do
      get "/my/auth/verify", params: { token: token }
      assert_redirected_to new_session_path
    end
  end

  test "un non-admin du hub est refusé (403)" do
    wallonie = hubs(:wallonie) # users(:two) y est simple membre
    InterfaceGrant.create!(user: users(:two), interface: "contacto", hub: wallonie)
    contact = wallonie.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                        email: "lea@example.com", member: members(:two_member))
    sign_in_as users(:two)
    post impersonate_contacto_contact_path(contact)
    assert_response :forbidden
  end

  test "un contact sans membre relié est refusé (422)" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Membre",
                                    email: "sans-membre@example.com")
    sign_in_as @admin
    post impersonate_contacto_contact_path(contact)
    assert_response :unprocessable_content
  end

  test "un contact sans e-mail est refusé (422)" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Email",
                                    email: "", member: members(:one_member))
    sign_in_as @admin
    post impersonate_contacto_contact_path(contact)
    assert_response :unprocessable_content
  end
end
