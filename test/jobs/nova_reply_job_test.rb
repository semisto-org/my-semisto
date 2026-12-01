require "test_helper"

class NovaReplyJobTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording.recordable
  end

  test "Nova brain returns a graceful placeholder when no API key is configured" do
    original = NovaBrain.method(:api_key)
    NovaBrain.define_singleton_method(:api_key) { nil }
    assert_equal NovaBrain::PLACEHOLDER, NovaBrain.respond(prompt: "salut", context: "")
  ensure
    NovaBrain.define_singleton_method(:api_key, original)
  end

  test "the job posts a reply authored by the Nova bot user" do
    line = @campfire.lines.create!(creator: @user, body: "@nova une idée de plante pour l'ombre ?")
    assert_difference -> { @campfire.lines.where(creator: User.nova).count }, 1 do
      NovaReplyJob.perform_now(line.id)
    end
  end
  # 2026-09-15 — Nova écrit en markdown léger ; sa ligne se rend RICHE. Avant,
  # « **gras** » restait littéral à l'écran : la ligne était stockée en texte et
  # seule la grammaire du salon (chat_body) la sauvait — pas celle des pings.
  test "la réponse de Nova est une ligne riche : le gras est du gras, le miroir texte reste plat" do
    line = @campfire.lines.create!(creator: @user, body: "@nova un plan ?")
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond) { |**| "Voici le **plan** :\n\n- semer\n- pailler" }
    NovaReplyJob.perform_now(line.id)
    reponse = @campfire.lines.where(creator: User.nova).last
    assert reponse.rich_body?, "la ligne de Nova porte un corps riche"
    assert_includes reponse.rich_body.to_s, "<strong>plan</strong>"
    assert_includes reponse.rich_body.to_s, "<li>semer</li>"
    assert_includes reponse.body, "Voici le plan :", "le miroir `body` est du texte plat"
    assert_not_includes reponse.body, "**", "sans marqueurs markdown"
    assert_not_includes reponse.body, "<strong>", "sans balises non plus"
  ensure
    NovaBrain.define_singleton_method(:respond, original)
  end
end
