require "test_helper"

# « Mon compte » v2 : les portes d'accès au compte (AccountSecurityController).
# À l'écran seulement (un jeton Bearer est refusé, 403 screen_only), jamais sous
# impersonation, et toujours sur MON compte. Personnes fictives.
class ApiAccountSecurityTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  BASE = "/api/v1/account".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def error_code = json.dig("error", "code")
  def bearer = { "Authorization" => "Bearer #{ApiToken.create!(user: @user, hub: @hub, name: "essai-#{SecureRandom.hex(3)}").raw_token}" }

  test "password: the current one is required, a blank new one refused, then it changes and the session stays" do
    patch "#{BASE}/password", params: { current_password: "faux", password: "nouveau-mot-de-passe", password_confirmation: "nouveau-mot-de-passe" },
                              headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal [ "current_password_invalid", "current_password" ], [ error_code, json.dig("error", "field") ]
    assert_includes json.dig("error", "messages").join, "ne correspond pas à ton mot de passe actuel"

    patch "#{BASE}/password", params: { current_password: "password", password: "" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "password", json.dig("error", "field")

    patch "#{BASE}/password", params: { current_password: "password", password: "nouveau-mot-de-passe", password_confirmation: "autre" },
                              headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert @user.reload.authenticate("password")

    patch "#{BASE}/password", params: { current_password: "password", password: "nouveau-mot-de-passe", password_confirmation: "nouveau-mot-de-passe" },
                              headers: ORIGIN, as: :json
    assert_response :success
    assert @user.reload.authenticate("nouveau-mot-de-passe")
    get "#{BASE}/api_tokens"
    assert_response :success, "la session courante reste ouverte"
  end

  test "password: ten wrong tries in three minutes, then 429" do
    LoginCode::Throttle.backend = ActiveSupport::Cache::MemoryStore.new
    10.times { patch "#{BASE}/password", params: { current_password: "faux", password: "x" * 12 }, headers: ORIGIN, as: :json }
    assert_response :unprocessable_content
    patch "#{BASE}/password", params: { current_password: "password", password: "x" * 12, password_confirmation: "x" * 12 }, headers: ORIGIN, as: :json
    assert_response :too_many_requests
    assert_equal "rate_limited", error_code
    assert @user.reload.authenticate("password")
  ensure
    LoginCode::Throttle.backend = nil
  end

  test "e-mail: the current password is required, a taken address is refused, then it changes" do
    patch "#{BASE}/email", params: { email_address: "lea.nouvelle@exemple.org", current_password: "faux" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal [ "current_password_invalid", "current_password" ], [ error_code, json.dig("error", "field") ]
    patch "#{BASE}/email", params: { email_address: "lea.nouvelle@exemple.org" }, headers: ORIGIN, as: :json
    assert_equal "current_password_invalid", error_code
    assert_equal "one@example.com", @user.reload.email_address

    patch "#{BASE}/email", params: { email_address: users(:two).email_address, current_password: "password" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "email_address", json.dig("error", "field")

    patch "#{BASE}/email", params: { email_address: "lea.nouvelle@exemple.org", current_password: "password" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "lea.nouvelle@exemple.org", json["email"]
    assert_equal "lea.nouvelle@exemple.org", @user.reload.email_address
  end

  test "password: changing it closes my other sessions, never the current one" do
    autre = @user.sessions.create!(user_agent: "autre appareil", ip_address: "192.0.2.1")
    current_ids = @user.sessions.pluck(:id) - [ autre.id ]
    patch "#{BASE}/password", params: { current_password: "password", password: "nouveau-mot-de-passe", password_confirmation: "nouveau-mot-de-passe" },
                              headers: ORIGIN, as: :json
    assert_response :success
    assert_not Session.exists?(autre.id), "l'autre session est fermée"
    assert_equal current_ids, @user.sessions.reload.pluck(:id), "la session courante reste"
    get "#{BASE}/api_tokens"
    assert_response :success
  end

  test "secondary addresses: add (with its link), resend, refuse an unconfirmed primary, remove; someone else's is not found" do
    # Le lien de confirmation à la nouvelle adresse, et l'avis à l'adresse principale.
    assert_emails 2 do
      post "#{BASE}/emails", params: { email: "lea.perso@exemple.org" }, headers: ORIGIN, as: :json
    end
    assert_response :created
    added = @user.member.secondary_emails.find_by!(email: "lea.perso@exemple.org")
    assert_equal [ { "id" => added.id, "email" => "lea.perso@exemple.org", "confirmed" => false } ], json["secondary_emails"]

    post "#{BASE}/emails", params: { email: "pas-une-adresse" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content

    assert_emails 2 do
      post "#{BASE}/emails/#{added.id}/resend", headers: ORIGIN, as: :json
    end
    post "#{BASE}/emails/#{added.id}/primary", headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "not_confirmed", error_code

    other = users(:two).member.secondary_emails.create!(email: "tom.perso@exemple.org")
    delete "#{BASE}/emails/#{other.id}", headers: ORIGIN, as: :json
    assert_response :not_found
    assert MemberEmail.exists?(other.id)

    delete "#{BASE}/emails/#{added.id}", headers: ORIGIN, as: :json
    assert_response :success
    assert_empty json["secondary_emails"]
  end

  test "avatar: from my own direct upload only" do
    file = file_fixture("avatar.png")
    blob = ActiveStorage::Blob.create_and_upload!(io: file.open, filename: "avatar.png", content_type: "image/png",
                                                  metadata: { "api_upload" => { "user_id" => @user.id, "hub_id" => @hub.id } })
    stranger = ActiveStorage::Blob.create_and_upload!(io: file.open, filename: "avatar.png", content_type: "image/png",
                                                      metadata: { "api_upload" => { "user_id" => users(:two).id, "hub_id" => @hub.id } })
    post "#{BASE}/avatar", params: { avatar: stranger.signed_id }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", error_code
    assert_not @user.reload.avatar.attached?

    post "#{BASE}/avatar", params: { avatar: blob.signed_id }, headers: ORIGIN, as: :json
    assert_response :success
    assert @user.reload.avatar.attached?
  end

  test "API tokens: listed, created with only the scopes I hold and shown once, then revoked" do
    get "#{BASE}/api_tokens"
    assert_response :success
    assert_includes json["grantable_scopes"], "projecto"
    assert_not_includes json["grantable_scopes"], "network"
    ApiToken::OBSOLETE_SCOPES.each do |scope|
      assert_not_includes json["grantable_scopes"], scope, "lentille obsolète hors cases à cocher"
      assert_not_includes json["out_of_reach"], scope, "lentille obsolète hors « hors de portée »"
    end
    assert_equal ApiToken::ISSUABLE_SCOPES - json["grantable_scopes"], json["out_of_reach"]
    out = json["out_of_reach"].first

    post "#{BASE}/api_tokens", params: { name: "terranova-cli", scopes: %w[network] }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "no_scope", error_code

    post "#{BASE}/api_tokens", params: { name: "terranova-cli", scopes: [ "projecto", out ].compact }, headers: ORIGIN, as: :json
    assert_response :created
    assert_includes response.headers["Cache-Control"], "no-store", "le secret ne reste dans aucun cache"
    token = @user.api_tokens.find(json.dig("created", "id"))
    assert_equal %w[projecto], token.scopes, "un accès hors de portée ne s'accorde pas"
    assert_equal token, ApiToken.authenticate(json["raw_token"])
    assert_equal "jamais utilisé", json.dig("created", "last_used")

    raw = json["raw_token"]
    get "#{BASE}/api_tokens"
    assert_not_includes response.body, raw, "le secret ne se relit jamais"

    other = ApiToken.create!(user: users(:two), hub: @hub, name: "le sien")
    delete "#{BASE}/api_tokens/#{other.id}", headers: ORIGIN, as: :json
    assert_response :not_found
    assert_nil other.reload.revoked_at

    delete "#{BASE}/api_tokens/#{token.id}", headers: ORIGIN, as: :json
    assert_response :success
    assert token.reload.revoked_at?
  end

  test "a Bearer token is refused everywhere, a write from another origin too" do
    auth = bearer
    get "#{BASE}/api_tokens", headers: auth
    assert_equal [ 403, "screen_only" ], [ response.status, error_code ]
    patch "#{BASE}/password", params: { current_password: "password", password: "x" * 12, password_confirmation: "x" * 12 }, headers: auth, as: :json
    assert_equal [ 403, "screen_only" ], [ response.status, error_code ]
    post "#{BASE}/api_tokens", params: { name: "x", scopes: %w[projecto] }, headers: auth, as: :json
    assert_equal [ 403, "screen_only" ], [ response.status, error_code ]
    patch "#{BASE}/email", params: { email_address: "vol@exemple.org" }, headers: auth, as: :json
    assert_equal [ 403, "screen_only" ], [ response.status, error_code ]
    assert @user.reload.authenticate("password")
    assert_equal "one@example.com", @user.email_address

    patch "#{BASE}/password", params: { current_password: "password", password: "x" * 12, password_confirmation: "x" * 12 },
                              headers: { "Origin" => "https://ailleurs.exemple.org" }, as: :json
    assert_response :forbidden
    assert @user.reload.authenticate("password")
  end

  test "while impersonating: the target's tokens can be read, nothing can be written" do
    @user.update!(superadmin: true)
    target = users(:two)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    get "#{BASE}/api_tokens"
    assert_response :success

    [
      [ :patch, "password", { current_password: "password", password: "x" * 12, password_confirmation: "x" * 12 } ],
      [ :patch, "email", { email_address: "vol@exemple.org", current_password: "password" } ],
      [ :post, "emails", { email: "vol@exemple.org" } ],
      [ :post, "api_tokens", { name: "x", scopes: %w[projecto] } ]
    ].each do |verb, chemin, params|
      send(verb, "#{BASE}/#{chemin}", params: params, headers: ORIGIN, as: :json)
      assert_equal [ 403, "impersonation_refused" ], [ response.status, error_code ], chemin
    end
    assert target.reload.authenticate("password")
    assert_equal "two@example.com", target.email_address
    assert_empty target.api_tokens
  end
end
