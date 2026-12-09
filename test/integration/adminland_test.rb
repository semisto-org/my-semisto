require "test_helper"

class AdminlandTest < ActionDispatch::IntegrationTest
  test "an admin can open Adminland" do
    sign_in_as users(:one) # admin of Wallonie
    post switch_hub_path(hubs(:wallonie))

    # Le tableau de bord est en React : l'adresse v1 y mène (ses chiffres et ses
    # droits sont prouvés par `api_my_hub_settings_test`).
    get adminland_root_path
    assert_redirected_to "/app/hub/settings/adminland"
    # Le CRM (contacts) a migré vers Contacto — plus de création de contact ici
    # (couverture : contacto_contacts_test). Décision Michael 2026-07-03.
  end

  # 1060 — inviting a brand-new person creates the user, grants hub access, and
  # emails them a login link so they can set a password.
  # ISC-614 — gelé HORS période calme : pendant elle, ce mail se tait
  # (comportement épinglé par quiet_email_period_test).
  test "inviting a new person emails them a login link" do
    travel_to Date.new(2026, 9, 10) do
      sign_in_as users(:one)
      post switch_hub_path(hubs(:wallonie))

      # #812 — l'email a changé de NATURE : plus un `PasswordsMailer.reset` nu
      # (un lien de réinitialisation sans un mot sur qui invite, où, ni pourquoi
      # — indistinguable d'un phishing pour qui n'a jamais entendu parler de
      # Terranova), mais une invitation qui dit le hub et l'invitant.
      assert_enqueued_email_with InvitationMailer, :invite, args: ->(args) { args.first.email_address == "nouvelle@example.com" } do
        assert_difference -> { User.count }, 1 do
          post hub_settings_people_path, params: { user: { name: "Nouvelle Recrue", email_address: "nouvelle@example.com" }, role: "member" }
        end
      end
      # …et l'invitation ENCHAÎNE sur « dans quels projets ? » : quelqu'un ajouté
      # au hub sans projet ouvre une application vide.
      assert_redirected_to new_hub_settings_invitation_assignment_path(
        user_ids: [ User.find_by!(email_address: "nouvelle@example.com").id ]
      )
    end
  end

  # 1060 — granting access to an EXISTING hub user must not re-send an invite.
  test "adding an existing user does not send an invite email" do
    sign_in_as users(:one)
    post switch_hub_path(hubs(:wallonie))
    hubs(:wallonie).memberships.find_by(user: users(:two))&.destroy

    assert_no_enqueued_emails do
      post hub_settings_people_path, params: { user: { name: users(:two).full_name, email_address: users(:two).email_address }, role: "member" }
    end
  end

  # Le refus d'un simple membre vit à l'API du tableau de bord (403), que l'écran
  # React lit : `api_my_hub_settings_test` (« adminland : un membre non admin »).
  test "a non-admin member gets a 403 from the Adminland dashboard API" do
    sign_in_as users(:two) # member of Wallonie
    post switch_hub_path(hubs(:wallonie))

    get "/api/v1/my/hub/settings/adminland"
    assert_response :forbidden
  end

  # ISC-371 — l'émission a quitté cette page pour le compte personnel : ce qui
  # reste ici est l'administration, c'est-à-dire révoquer le jeton de quelqu'un.
  test "an admin can revoke an API token issued on the hub" do
    sign_in_as users(:one)
    post switch_hub_path(hubs(:wallonie))

    token = ApiToken.create!(user: users(:two), hub: hubs(:wallonie),
                             name: "Site web", scopes: %w[projecto])

    get hub_settings_api_tokens_path
    assert_response :success

    delete revoke_hub_settings_api_token_path(token)
    assert token.reload.revoked_at.present?
  end

  test "the admin token list shows when each token was last used" do
    sign_in_as users(:one)
    post switch_hub_path(hubs(:wallonie))

    used = ApiToken.create!(user: users(:two), hub: hubs(:wallonie), name: "Script", scopes: %w[projecto])
    used.update_column(:last_used_at, 3.hours.ago)
    ApiToken.create!(user: users(:two), hub: hubs(:wallonie), name: "Jamais", scopes: %w[projecto])

    get hub_settings_api_tokens_path
    assert_select "[data-testid=api-token-last-used]", text: /Dernière utilisation : il y a environ 3 heures/
    assert_select "[data-testid=api-token-last-used]", text: /Jamais utilisé/
  end

  # 1185 — "Send a login link": the people screen exposes a per-person button
  # that emails a password-reset/login link (reuses PasswordsMailer.reset).
  test "an admin can send a login link to a person" do
    sign_in_as users(:one)
    post switch_hub_path(hubs(:wallonie))

    get hub_settings_people_path
    assert_response :success
    assert_select "[data-testid=send-login-link]"

    member = hubs(:wallonie).memberships.find_by(user: users(:two))
    assert_enqueued_email_with PasswordsMailer, :reset, args: [ users(:two), { from_admin: true } ] do
      post login_link_hub_settings_person_path(member)
    end
    assert_redirected_to hub_settings_people_path
  end

  # 1093 — the people screen exposes a "Retirer" button that removes a hub membership.
  test "an admin can remove a person from the hub" do
    sign_in_as users(:one)
    post switch_hub_path(hubs(:wallonie))

    get hub_settings_people_path
    assert_response :success
    assert_select "[data-testid=remove-person]"

    member = hubs(:wallonie).memberships.find_by(user: users(:two))
    assert_difference -> { hubs(:wallonie).memberships.count }, -1 do
      delete hub_settings_person_path(member)
    end
    assert_redirected_to hub_settings_people_path
    assert_nil hubs(:wallonie).memberships.find_by(user: users(:two))
  end

  # 1132 : section « Administrateurs » dédiée sur le dashboard Adminland (React :
  # l'API rend la liste, l'écran l'affiche).
  test "le dashboard Adminland liste les administrateurs du hub" do
    sign_in_as users(:one) # admin de Wallonie
    post switch_hub_path(hubs(:wallonie))

    get "/api/v1/my/hub/settings/adminland"
    assert_response :success
    admins = JSON.parse(response.body).dig("hub_adminland", "admins")
    assert_includes admins.map { |a| a["id"] }, users(:one).id
    assert_includes admins.map { |a| a["display_name"] }, users(:one).display_name
  end
end
