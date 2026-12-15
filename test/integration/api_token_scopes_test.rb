require "test_helper"

class ApiTokenScopesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @user)
    Recording.compose!(bucket: @project, creator: @user, recordable: MessageBoard.new, title: "Board")
  end

  test "a hub token created without explicit scopes defaults to projecto" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "t")
    assert_equal [ "projecto" ], token.scopes
  end

  test "an unknown scope is rejected" do
    token = ApiToken.new(user: @user, hub: @hub, name: "t", scopes: [ "bogus" ])
    assert_not token.valid?
    assert_includes token.errors.attribute_names, :scopes
  end

  test "obsolete lenses stay known for existing tokens but leave the create catalog" do
    ApiToken::OBSOLETE_SCOPES.each do |scope|
      assert_includes ApiToken::SCOPES, scope
      assert_not_includes ApiToken::ISSUABLE_SCOPES, scope
      assert_not_includes Oauth::TokensController::TOKEN_SCOPES, scope
    end

    grant!(@user, :conceptio, hub: @hub)
    grant!(@user, :planto)
    offered = ApiToken.grantable_scopes_for(@user, @hub)
    ApiToken::OBSOLETE_SCOPES.each { |scope| assert_not_includes offered, scope }

    historical = ApiToken.create!(user: @user, hub: @hub, name: "héritage", scopes: %w[projecto conceptio])
    assert_includes historical.effective_scopes(@hub), "conceptio"
  end

  test "a projecto token reads hub-scoped recordings" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "ok", scopes: [ "projecto" ])
    get "/api/v1/recordings", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
  end

  test "a planto-only token WITH a hub is refused by the scope gate" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "planto", scopes: [ "planto" ])
    get "/api/v1/recordings", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "a planto token WITHOUT a hub reads no hub-scoped data (isolation)" do
    token = ApiToken.create!(user: @user, hub: nil, name: "planto-global", scopes: [ "planto" ])
    get "/api/v1/recordings", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_not_equal 200, response.status
  end

  # L'enforcement est un before_action sur le contrôleur polymorphe unique
  # (RecordingsController sert TOUS les recordables) : le refus tient donc sur
  # toute action recordable, pas seulement l'index. On prouve create bloqué.
  test "a planto-only token cannot create any recordable (polymorphic guard)" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "planto", scopes: [ "planto" ])
    assert_no_difference -> { Recording.count } do
      post "/api/v1/recordings",
        params: { recordable_type: "MessageBoard", project_id: @project.id },
        headers: { "Authorization" => "Bearer #{token.raw_token}" }
    end
    assert_response :forbidden
  end

  # ── ISC-372 : un jeton ne donne jamais plus que son porteur ────────────────
  #
  # Le formulaire d'émission acceptait n'importe quel scope sauf `network`, et
  # `require_scope!` ne regardait que ce que le jeton PORTE. Un membre sans
  # InterfaceGrant pouvait donc s'émettre un jeton `administratio` et lire la
  # comptabilité du hub. Ces probes sont négatives : elles rougissent si
  # l'intersection disparaît.

  test "an administratio token issued by a member WITHOUT the grant is inert" do
    member = users(:two)
    assert_not member.granted?(:administratio, hub: @hub), "prémisse : le membre n'a pas le grant"
    token = ApiToken.create!(user: member, hub: @hub, name: "escalade", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    @hub.expenses.create!(name: "Salaire", supplier: "X", vat_rate: "21",
                          amount_excl_vat_cents: 500_000, invoice_date: Date.new(2026, 6, 1))

    get "/api/v1/administratio/expenses", headers: auth
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/administratio/expenses",
         params: { name: "Injecté", supplier: "Y", vat_rate: "21",
                   amount_excl_vat_cents: 100, invoice_date: "2026-06-01" },
         headers: auth
    assert_response :forbidden
  end

  test "the same token works once the grant is posted" do
    member = users(:two)
    token = ApiToken.create!(user: member, hub: @hub, name: "légitime", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/administratio/expenses", headers: auth
    assert_response :forbidden

    grant!(member, :administratio, hub: @hub)

    get "/api/v1/administratio/expenses", headers: auth
    assert_response :success
  end

  # ── ISC-373 : révoquer un droit ferme le jeton dans la seconde ─────────────

  test "removing the grant closes the token on the NEXT request, without revoking it" do
    member = users(:two)
    grant = grant!(member, :nurserio, hub: @hub)
    token = ApiToken.create!(user: member, hub: @hub, name: "pépinière", scopes: %w[nurserio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/nurserio/sites", headers: auth
    assert_response :success

    grant.destroy!

    get "/api/v1/nurserio/sites", headers: auth
    assert_response :forbidden
    assert_nil token.reload.revoked_at, "le jeton se ferme sans avoir eu besoin d'être révoqué"
  end

  # ── Les scopes effectifs sont ce que `terranova me` doit rendre (ISC-378) ──

  test "effective_scopes intersects what the token carries with what its bearer holds" do
    member = users(:two)
    grant!(member, :nurserio, hub: @hub)
    token = ApiToken.create!(user: member, hub: @hub, name: "mixte",
                             scopes: %w[projecto nurserio administratio])

    assert_equal %w[projecto nurserio], token.effective_scopes(@hub)
    assert_equal %w[projecto nurserio administratio], token.scopes,
      "les scopes PORTÉS ne sont pas réécrits — seule leur exécution est filtrée"
  end

  test "a network scope requires superadmin, not merely the scope" do
    member = users(:two)
    assert_not member.superadmin?
    token = ApiToken.create!(user: member, hub: nil, name: "réseau", scopes: %w[network])

    get "/api/v1/hubs", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_empty token.effective_scopes(@hub)
  end
end
