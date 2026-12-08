require "test_helper"

# Server-side coverage for the inbound chatbot webhook (issue #49).
#
# The endpoint POST /chatbots/:token/lines is UNAUTHENTICATED at the session
# level — its only authority is the URL token, which resolves to exactly one
# Chatbot, hence exactly one campfire, hence exactly one hub. The token is the
# whole security boundary, so these tests pin: valid token writes a line authored
# by the chatbot into ITS campfire; unknown/inactive token is a flat 404 (no
# existence leak); a token never reaches another hub's campfire; and the endpoint
# writes nothing beyond that single line.
#
# Per project rule: integration tests assert HTTP status (show_exceptions
# :rescuable turns RecordNotFound into 404), never assert_raises.
class ChatbotsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording.recordable
    @chatbot = @campfire.chatbots.create!(name: "GitHub", service: "github")
  end

  # ── Endpoint entrant : token valide ───────────────────────────────────────
  test "token valide → crée une CampfireLine authorée par le chatbot dans SA campfire" do
    assert_difference -> { @campfire.lines.count }, 1 do
      post chatbot_lines_path(@chatbot.token), params: { body: "push sur main" }
    end
    assert_response :created

    line = @campfire.lines.order(:created_at).last
    assert_equal @chatbot, line.chatbot, "ligne attribuée au chatbot"
    assert_nil line.creator, "jamais attribuée à un User"
    assert_equal @chatbot, line.author
    assert_equal "push sur main", line.body
  end

  test "token valide accepte aussi le param imbriqué chatbot_line[body]" do
    assert_difference -> { @campfire.lines.count }, 1 do
      post chatbot_lines_path(@chatbot.token), params: { chatbot_line: { body: "deploy ok" } }
    end
    assert_response :created
    assert_equal "deploy ok", @campfire.lines.order(:created_at).last.body
  end

  # ── Endpoint entrant : refus ───────────────────────────────────────────────
  test "token inconnu → 404, aucune écriture" do
    assert_no_difference -> { CampfireLine.count } do
      post chatbot_lines_path("token-inconnu-xxxx"), params: { body: "intrusion" }
    end
    assert_response :not_found
  end

  test "chatbot inactif → 404 (pas de fuite d'existence), aucune écriture" do
    @chatbot.update!(active: false)

    assert_no_difference -> { CampfireLine.count } do
      post chatbot_lines_path(@chatbot.token), params: { body: "tentative" }
    end
    assert_response :not_found
  end

  test "body vide → ligne non créée (422, validation présence)" do
    assert_no_difference -> { CampfireLine.count } do
      post chatbot_lines_path(@chatbot.token), params: { body: "" }
    end
    assert_response :unprocessable_entity
  end

  # ── Isolation hub ──────────────────────────────────────────────────────────
  test "isolation hub : le token n'écrit que dans SA campfire, jamais celle d'un autre hub" do
    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Altre cercle", kind: "circle", creator: @user)
    other_campfire = other_project.install_tool!(kind: "campfire", name: "Xat", creator: @user).root_recording.recordable

    post chatbot_lines_path(@chatbot.token), params: { body: "ne doit aller que dans wallonie" }
    assert_response :created

    assert_equal 1, @campfire.lines.count, "écrit dans la campfire du chatbot"
    assert_equal 0, other_campfire.lines.count, "n'écrit jamais dans la campfire d'un autre hub"
    assert_equal @hub, @campfire.lines.last.chatbot.hub
  end

  # ── Aucune écriture au-delà de poster une ligne ───────────────────────────
  test "le contrôleur entrant ne crée aucun Chatbot (pas de gestion via le token)" do
    assert_no_difference -> { Chatbot.count } do
      post chatbot_lines_path(@chatbot.token), params: { body: "salut" }
    end
    assert_response :created
  end

  test "endpoint entrant : seul POST lines existe, pas d'autre verbe exposé" do
    # Le webhook n'expose qu'un POST de ligne — un GET sur le même chemin n'est
    # pas routé (aucune lecture/listing via le token). show_exceptions :rescuable
    # rend l'absence de route en 404, pas en exception levée (règle projet).
    get "/chatbots/#{@chatbot.token}/lines"
    assert_response :not_found
  end

  # ── Rendu : ligne authorée chatbot (badge), pas un User ───────────────────
  test "ligne de chatbot rendue dans le chat : nom du chatbot + badge, user_id nil" do
    line = @chatbot.post_line("commit abc123")
    assert_nil line.creator_id, "user_id nil sur une ligne de chatbot"
    assert_equal @chatbot, line.author

    sign_in_as @user
    post switch_hub_path(@hub)
    get messagerie_salon_path(@campfire.recording)

    assert_response :success
    assert_match "GitHub", response.body, "le nom du chatbot apparaît, pas un User"
    assert_match "commit abc123", response.body
    assert_match ApplicationController.helpers.avatar_bg(@chatbot), response.body, "avatar dérivé du chatbot (pas d'un User)"
    # Le badge « non-humain » est rendu dès que la ligne a un chatbot (markup présent
    # même si la valeur i18n n'est pas encore livrée).
    assert_select_badge = response.body.include?("uppercase tracking-wide")
    assert assert_select_badge, "badge chatbot rendu sur la ligne"
  end

  # ── #247 — l'écran de gestion, en React depuis 2026-12 (`/app/chats/:id/chatbots`) ──
  # Les gestes passent par l'API (`/api/v1/recordings/:id/chatbots`, couverte par
  # api_parite_projets_test) ; l'écran reçoit en plus ce que la v1 affichait.
  test "l'adresse v1 de l'écran mène à l'écran React ; le chat y renvoie" do
    sign_in_as @user
    post switch_hub_path(@hub)

    get campfire_chatbots_path(@campfire.recording)
    assert_redirected_to "/app/chats/#{@campfire.recording.id}/chatbots"
    get messagerie_salon_path(@campfire.recording)
    assert_select "a[href=?][data-testid=chatbots-link]", "/app/chats/#{@campfire.recording.id}/chatbots"
  end

  test "qui ne fait que lire le projet ne se voit pas proposer « Chatbots »" do
    autre = users(:two)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    salon = Current.set(user: autre, hub: @hub) do
      fermé = Project.create!(hub: @hub, name: "Standard fermé", kind: "circle", creator: autre, access: "invite_only")
      fermé.project_memberships.find_or_create_by!(user: autre)
      fermé.install_tool!(kind: "campfire", name: "Chat fermé", creator: autre).root_recording
    end
    sign_in_as @user
    post switch_hub_path(@hub)

    get messagerie_salon_path(salon)
    assert_response :success
    # La barre d'outils d'un lecteur n'a pas de menu du tout : l'entrée n'y est pas.
    assert_select "[data-testid=pt-lecture-seule]"
    assert_select "[data-testid=chatbots-link]", false
  end

  test "l'écran (session) reçoit le salon, son projet et l'URL de webhook de chaque bot ; un jeton, pas de secret" do
    sign_in_as @user
    post switch_hub_path(@hub)

    get "/api/v1/recordings/#{@campfire.recording.id}/chatbots"
    assert_response :success
    json = JSON.parse(response.body)
    bot = json["chatbots"].sole
    assert_equal [ "GitHub", true, chatbot_lines_url(@chatbot.token) ], bot.values_at("name", "active", "webhook_url")
    assert_equal [ @campfire.recording.id, "Chat" ], json["campfire"].values_at("id", "title")
    assert_equal [ "Cercle IT", "/app/projets/#{@project.id}" ], json.dig("campfire", "project").values_at("name", "href")

    token = ApiToken.create!(user: @user, hub: @hub, name: "outil", scopes: %w[projecto])
    get "/api/v1/recordings/#{@campfire.recording.id}/chatbots", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    json = JSON.parse(response.body)
    assert_nil json["campfire"]
    assert_not json["chatbots"].sole.key?("token")
    assert_not json["chatbots"].sole.key?("webhook_url")
  end

  test "isolation : le salon d'un autre hub est introuvable, à l'écran comme par l'API" do
    sign_in_as @user
    post switch_hub_path(@hub)

    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Altre", kind: "circle", creator: @user)
    other_campfire = other_project.install_tool!(kind: "campfire", name: "Xat", creator: @user).root_recording

    get "/api/v1/recordings/#{other_campfire.id}/chatbots"
    assert_response :not_found
  end

  test "un salon à la corbeille : ses chatbots ne se gèrent plus (404) et son webhook ne poste plus" do
    sign_in_as @user
    post switch_hub_path(@hub)
    @campfire.recording.trash!

    get "/api/v1/recordings/#{@campfire.recording.id}/chatbots"
    assert_response :not_found
    post "/api/v1/recordings/#{@campfire.recording.id}/chatbots", params: { name: "Sentry", service: "sentry" }, as: :json,
         headers: { "Origin" => "http://www.example.com" }
    assert_response :not_found
    assert_equal 1, @campfire.chatbots.count

    assert_nil Chatbot.live(@chatbot.token)
    assert_no_difference -> { CampfireLine.count } do
      post chatbot_lines_path(@chatbot.token), params: { body: "dans la corbeille" }
    end
    assert_response :not_found
  end

  test "l'outil Chat coupé dans le hub : les chatbots de ses salons ne se gèrent plus (404)" do
    sign_in_as @user
    post switch_hub_path(@hub)
    @hub.disable_tool!("campfire")

    get "/api/v1/recordings/#{@campfire.recording.id}/chatbots"
    assert_response :not_found
    patch "/api/v1/recordings/#{@campfire.recording.id}/chatbots/#{@chatbot.id}", params: { active: false }, as: :json,
          headers: { "Origin" => "http://www.example.com" }
    assert_response :not_found
    assert @chatbot.reload.active

    @hub.enable_tool!("campfire")
    get "/api/v1/recordings/#{@campfire.recording.id}/chatbots"
    assert_response :success
  end

  test "un 422 nomme ses champs, pour que l'écran marque le champ fautif" do
    sign_in_as @user
    post switch_hub_path(@hub)
    patch "/api/v1/recordings/#{@campfire.recording.id}/chatbots/#{@chatbot.id}", params: { name: "" }, as: :json,
          headers: { "Origin" => "http://www.example.com" }
    assert_response :unprocessable_content
    assert_equal "invalid", response.parsed_body.dig("error", "code")
    assert_equal [ "name" ], response.parsed_body.dig("error", "fields")
    assert_equal "GitHub", @chatbot.reload.name
  end
end
