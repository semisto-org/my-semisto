require "test_helper"

# ISC-371 — jetons API personnels. Décision Michael du 2026-07-31 : « il faut que
# les tokens API soient gérés au niveau de l'utilisateur et non du hub ».
#
# Avant : l'émission vivait dans `HubSettings::ApiTokensController`, sous
# `require_admin`. Un membre ordinaire ne pouvait obtenir aucun jeton, donc ne
# pouvait pas utiliser l'API — ni, demain, le CLI. Le test central est l'anti-probe
# de l'ISC : un membre SANS rôle admin crée un jeton et exécute une commande de
# lecture ET une commande d'écriture.
class AccountApiTokensTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @member = users(:two)   # simple membre du hub — PAS admin
    @admin = users(:one)
    assert_not @member.memberships.find_by(hub: @hub)&.admin?, "prémisse : le porteur n'est pas admin"
  end

  # ── L'anti-probe d'ISC-371 ─────────────────────────────────────────────────

  test "a non-admin member issues a token and uses it to READ and to WRITE" do
    sign_in_as @member
    post switch_hub_path(@hub)

    get api_tokens_account_path
    assert_redirected_to "/app/account/api_tokens", "la page des jetons doit être atteignable sans être admin"

    post api_tokens_account_path, params: { api_token: { name: "terranova-cli", scopes: %w[projecto] } }
    assert_redirected_to api_tokens_account_path

    token = @member.api_tokens.order(:created_at).last
    assert_equal %w[projecto], token.scopes
    raw = flash[:notice][/: (\S+)\z/, 1]
    assert raw.present?, "le secret doit être montré une fois, à la création"

    # Et il doit être LISIBLE à l'écran : un secret qui n'est jamais affiché rend
    # le jeton inutilisable, puisqu'il n'est stocké qu'en empreinte.
    follow_redirect!
    assert_match raw, response.body, "le secret doit apparaître sur la page qui suit la création"

    auth = { "Authorization" => "Bearer #{raw}" }

    # Lecture.
    project = Project.create!(hub: @hub, name: "Chantier", kind: "circle",
                              creator: @admin, access: "all_access")
    Recording.compose!(bucket: project, creator: @admin, recordable: MessageBoard.new, title: "Board")

    get "/api/v1/recordings", headers: auth
    assert_response :success

    # Écriture.
    assert_difference -> { Recording.count }, 1 do
      post "/api/v1/recordings",
           params: { type: "Todoset", project_id: project.id, title: "Ma liste" }, headers: auth
    end
    assert_response :created
  end

  # ── ISC-372 côté écran : la page ne propose pas ce qu'elle ne peut pas donner

  test "the form offers only the scopes the user actually holds" do
    sign_in_as @member
    post switch_hub_path(@hub)
    get "/api/v1/account/api_tokens"
    assert_response :success
    json = JSON.parse(response.body)

    assert_includes json["grantable_scopes"], "projecto"
    assert_not_includes json["grantable_scopes"], "administratio", "un scope sans grant ne doit pas être proposé"
    assert_includes json["out_of_reach"], "administratio", "ce qui est hors de portée est dit, pas caché"
    ApiToken::OBSOLETE_SCOPES.each do |scope|
      assert_not_includes json["grantable_scopes"], scope
      assert_not_includes json["out_of_reach"], scope
    end
  end

  test "the form reflects a grant as soon as it is posted" do
    grant!(@member, :administratio, hub: @hub)
    sign_in_as @member
    post switch_hub_path(@hub)
    get "/api/v1/account/api_tokens"

    assert_includes JSON.parse(response.body)["grantable_scopes"], "administratio"
  end

  test "an obsolete scope is ignored even when the bearer still holds its grant" do
    grant!(@member, :conceptio, hub: @hub)
    sign_in_as @member
    post switch_hub_path(@hub)

    post api_tokens_account_path,
         params: { api_token: { name: "Ancien", scopes: %w[projecto conceptio] } }

    assert_equal %w[projecto], @member.api_tokens.order(:created_at).last.scopes
  end

  test "asking for a scope one does not hold does not grant it" do
    sign_in_as @member
    post switch_hub_path(@hub)

    post api_tokens_account_path,
         params: { api_token: { name: "Malin", scopes: %w[projecto administratio network] } }

    assert_equal %w[projecto], @member.api_tokens.order(:created_at).last.scopes
  end

  test "a token with no holdable scope at all is refused rather than born empty" do
    sign_in_as @member
    post switch_hub_path(@hub)

    assert_no_difference -> { ApiToken.count } do
      post api_tokens_account_path, params: { api_token: { name: "Vide", scopes: %w[administratio] } }
    end
    assert_redirected_to api_tokens_account_path
    assert flash[:alert].present?
  end

  # ── Isolation : on ne gère que les siens ───────────────────────────────────

  test "one only ever sees and revokes one's own tokens" do
    mine = ApiToken.create!(user: @member, hub: @hub, name: "à moi", scopes: %w[projecto])
    theirs = ApiToken.create!(user: @admin, hub: @hub, name: "à l'autre", scopes: %w[projecto])

    sign_in_as @member
    post switch_hub_path(@hub)
    get "/api/v1/account/api_tokens"
    assert_response :success
    assert_match "à moi", response.body
    assert_no_match(/à l'autre/, response.body)

    # Le chemin porte un :id — mais il est cherché DANS les siens.
    delete revoke_api_token_account_path(theirs)
    assert_response :not_found
    assert_nil theirs.reload.revoked_at

    delete revoke_api_token_account_path(mine)
    assert_not_nil mine.reload.revoked_at
  end

  test "the tokens page is part of the account screens (redirects to React)" do
    sign_in_as @member
    get api_tokens_account_path
    assert_redirected_to "/app/account/api_tokens"
  end

  # ── Ce que /hub_settings garde, et ce qu'il perd ───────────────────────────

  test "hub settings still lists and revokes, but no longer issues" do
    @member.update!(full_name: "Maïlys Dubois") # la fixture n'en porte pas ; on veut voir le porteur
    token = ApiToken.create!(user: @member, hub: @hub, name: "du membre", scopes: %w[projecto])

    sign_in_as @admin
    post switch_hub_path(@hub)

    get "/api/v1/my/hub/settings/api_tokens"
    assert_response :success
    ligne = response.parsed_body["hub_api_tokens"]["tokens"].find { |t| t["id"] == token.id }
    assert_equal "du membre", ligne["name"]
    assert_equal @member.full_name, ligne["owner"], "l'admin voit QUI détient le jeton" # #1063 : Adminland : nom complet

    delete revoke_hub_settings_api_token_path(token)
    assert_not_nil token.reload.revoked_at
  end

  test "the issuing route no longer exists under hub settings" do
    declared = Rails.application.routes.routes.map { |r| [ r.verb, r.path.spec.to_s ] }

    assert_not_includes declared, [ "POST", "/hub_settings/api_tokens(.:format)" ],
      "l'émission ne doit plus être atteignable derrière require_admin"
    assert_includes declared, [ "GET", "/hub_settings/api_tokens(.:format)" ],
      "la vue d'administration, elle, reste"
    assert_includes declared, [ "POST", "/account/api_tokens(.:format)" ],
      "et l'émission a bien un chemin personnel"
  end
end
