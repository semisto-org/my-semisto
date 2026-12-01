require "test_helper"

# Server-side coverage for the Chatbot model (issue #49): an inbound webhook
# integration that posts into a project Campfire, authenticated by a
# non-guessable URL token. Off-spine (not a Recording); reaches its hub through
# campfire → bucket (Project) → hub, so hub isolation is inherited structurally.
class ChatbotTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording.recordable
  end

  test "valide avec name + service + campfire, token auto-généré" do
    bot = @campfire.chatbots.create!(name: "GitHub", service: "github")

    assert bot.persisted?
    assert_equal "GitHub", bot.name
    assert_equal "github", bot.service
    assert bot.active, "actif par défaut"
    assert_equal @campfire, bot.campfire
  end

  test "name et service requis" do
    bot = @campfire.chatbots.build(name: nil, service: nil)

    assert_not bot.valid?
    assert bot.errors.key?(:name)
    assert bot.errors.key?(:service)
  end

  test "token unique, non vide et non devinable (longueur >= 24)" do
    a = @campfire.chatbots.create!(name: "A", service: "github")
    b = @campfire.chatbots.create!(name: "B", service: "gitlab")

    assert a.token.present?
    assert b.token.present?
    assert_not_equal a.token, b.token, "deux chatbots ne partagent jamais un token"
    assert_operator a.token.length, :>=, 24, "token assez long pour ne pas être devinable"
  end

  test "token unique au niveau modèle (uniqueness validée)" do
    a = @campfire.chatbots.create!(name: "A", service: "github")
    dup = @campfire.chatbots.build(name: "B", service: "gitlab", token: a.token)

    assert_not dup.valid?
    assert dup.errors.key?(:token)
  end

  test "regenerate_token change le token (révocation/rotation)" do
    bot = @campfire.chatbots.create!(name: "A", service: "github")
    original = bot.token

    bot.regenerate_token

    assert_not_equal original, bot.reload.token
  end

  test "active scope ne retourne que les chatbots actifs" do
    on = @campfire.chatbots.create!(name: "On", service: "github")
    off = @campfire.chatbots.create!(name: "Off", service: "gitlab", active: false)

    actifs = @campfire.chatbots.active
    assert_includes actifs, on
    assert_not_includes actifs, off
  end

  test "live(token) résout un chatbot actif, nil sinon" do
    bot = @campfire.chatbots.create!(name: "A", service: "github")

    assert_equal bot, Chatbot.live(bot.token)
    assert_nil Chatbot.live("token-inconnu"), "token inconnu → nil"
  end

  test "live(token) refuse un chatbot inactif (nil, pas de fuite d'existence)" do
    bot = @campfire.chatbots.create!(name: "A", service: "github", active: false)

    assert_nil Chatbot.live(bot.token), "chatbot désactivé → nil comme un token inconnu"
  end

  test "rattachement : atteint son hub via campfire → bucket → hub" do
    bot = @campfire.chatbots.create!(name: "A", service: "github")

    assert_equal @hub, bot.hub
  end

  test "post_line crée une CampfireLine authorée par le chatbot dans SA campfire" do
    bot = @campfire.chatbots.create!(name: "A", service: "github")

    line = nil
    assert_difference -> { CampfireLine.count }, 1 do
      line = bot.post_line("deploy ok")
    end

    assert_equal @campfire, line.campfire
    assert_equal bot, line.chatbot
    assert_nil line.creator, "jamais attribuée à un User"
    assert_equal bot, line.author
    assert_equal "deploy ok", line.body
  end

  test "display_name = name et chatbot? vrai (rendu sans type-check)" do
    bot = @campfire.chatbots.create!(name: "GitHub", service: "github")

    assert_equal "GitHub", bot.display_name
    assert bot.chatbot?
  end
end
