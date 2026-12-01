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
    get campfire_path(@campfire.recording)

    assert_response :success
    assert_match "GitHub", response.body, "le nom du chatbot apparaît, pas un User"
    assert_match "commit abc123", response.body
    assert_match ApplicationController.helpers.avatar_bg(@chatbot), response.body, "avatar dérivé du chatbot (pas d'un User)"
    # Le badge « non-humain » est rendu dès que la ligne a un chatbot (markup présent
    # même si la valeur i18n n'est pas encore livrée).
    assert_select_badge = response.body.include?("uppercase tracking-wide")
    assert assert_select_badge, "badge chatbot rendu sur la ligne"
  end

  # ── #247 — écran de gestion authentifié (index/create/update/regenerate/destroy) ──
  test "GET /campfires/:id/chatbots renders the management screen (200, plus de 406)" do
    sign_in_as @user
    post switch_hub_path(@hub)

    get campfire_chatbots_path(@campfire.recording)
    assert_response :success
    assert_select "[data-testid=chatbot-create-form]"
    # la liste montre le chatbot existant + son URL de webhook copiable
    assert_select "[data-testid=chatbot-row]"
    assert_match chatbot_lines_url(@chatbot.token), response.body
  end

  test "the campfire page links to the chatbots management screen (#247)" do
    sign_in_as @user
    post switch_hub_path(@hub)

    get campfire_path(@campfire.recording)
    assert_response :success
    assert_select "a[href=?][data-testid=chatbots-link]", campfire_chatbots_path(@campfire.recording)
  end

  test "creating a chatbot from the screen adds it and flashes FR (#247)" do
    sign_in_as @user
    post switch_hub_path(@hub)

    assert_difference -> { @campfire.chatbots.count }, 1 do
      post campfire_chatbots_path(@campfire.recording), params: { chatbot: { name: "Sentry", service: "sentry" } }
    end
    assert_redirected_to campfire_chatbots_path(@campfire.recording)
    assert_equal I18n.t("flash.chatbots.created"), flash[:notice]
  end

  test "renaming a chatbot updates its name without deactivating it (#247)" do
    sign_in_as @user
    post switch_hub_path(@hub)

    assert @chatbot.active?
    patch campfire_chatbot_path(@campfire.recording, @chatbot), params: { chatbot: { name: "GitLab" } }
    assert_redirected_to campfire_chatbots_path(@campfire.recording)
    @chatbot.reload
    assert_equal "GitLab", @chatbot.name
    assert @chatbot.active?, "un renommage ne doit jamais désactiver le chatbot"
  end

  test "toggling active off then on (#247)" do
    sign_in_as @user
    post switch_hub_path(@hub)

    patch campfire_chatbot_path(@campfire.recording, @chatbot), params: { chatbot: { active: false } }
    assert_not @chatbot.reload.active?
    patch campfire_chatbot_path(@campfire.recording, @chatbot), params: { chatbot: { active: true } }
    assert @chatbot.reload.active?
  end

  test "regenerating the token changes it and the webhook URL (#247)" do
    sign_in_as @user
    post switch_hub_path(@hub)

    old = @chatbot.token
    post regenerate_campfire_chatbot_path(@campfire.recording, @chatbot)
    assert_redirected_to campfire_chatbots_path(@campfire.recording)
    assert_not_equal old, @chatbot.reload.token
  end

  test "deleting a chatbot from the screen removes it (#247)" do
    sign_in_as @user
    post switch_hub_path(@hub)

    assert_difference -> { @campfire.chatbots.count }, -1 do
      delete campfire_chatbot_path(@campfire.recording, @chatbot)
    end
    assert_redirected_to campfire_chatbots_path(@campfire.recording)
  end

  test "hub isolation: chatbots screen of another hub's campfire is 404 (#247)" do
    sign_in_as @user
    post switch_hub_path(@hub)

    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Altre", kind: "circle", creator: @user)
    other_campfire = other_project.install_tool!(kind: "campfire", name: "Xat", creator: @user).root_recording

    get campfire_chatbots_path(other_campfire)
    assert_response :not_found
  end
end
