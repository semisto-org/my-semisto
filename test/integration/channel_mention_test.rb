require "test_helper"

# « @canal » (Michael, 2026-10-26) — dans la Messagerie, comme le @channel de
# Slack : prévient TOUS les membres du canal, d'une voix de mention. Un canal en
# sourdine ne se fait pas réveiller par @canal ; une citation nominative, si.
class ChannelMentionTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    @third_one = User.create!(email_address: "troisieme@example.org", password: "secret-1234", first_name: "Tiers", last_name: "Membre")
    [ @me, @other_one, @third_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @project = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @other_one)
    [ @other_one, @me, @third_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @channel = @project.tools.find_by(kind: "campfire")&.root_recording ||
             @project.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    # Personne n'est abonné : seul @canal peut prévenir.
    @channel.subscriptions.delete_all
    @channel.recordable.update_column(:last_activity_at, 1.minute.ago) # pas de réveil (#795)
  end

  def campfire = @channel.recordable

  def mentions_for(user) = Notification.where(recipient: user, kind: "mention")

  test "@canal prévient chaque membre du canal, sauf l'auteur" do
    campfire.lines.create!(creator: @other_one, body: "@canal réunion demain à 9 h")

    assert mentions_for(@me).exists?
    assert mentions_for(@third_one).exists?
    assert_not Notification.where(recipient: @other_one).exists?, "l'auteur ne se prévient pas"
  end

  test "@channel marche aussi, @canalisation non" do
    campfire.lines.create!(creator: @other_one, body: "@channel on y va")
    assert mentions_for(@me).exists?

    Notification.delete_all
    campfire.lines.create!(creator: @other_one, body: "La @canalisation est bouchée, et mon@canal non plus")
    assert_not mentions_for(@me).exists?
  end

  test "un canal en sourdine n'est pas réveillé par @canal, une citation nominative si" do
    ChannelMute.mute!(@me, campfire)

    campfire.lines.create!(creator: @other_one, body: "@canal tout le monde ?")
    assert_not Notification.where(recipient: @me).exists?, "la sourdine tient face à @canal"
    assert mentions_for(@third_one).exists?

    campfire.lines.create!(creator: @other_one, body: "@canal et surtout @#{@me.handle}")
    assert mentions_for(@me).exists?, "une citation nominative passe la sourdine"
  end

  test "une seule notification par personne quand @canal et une citation se croisent" do
    campfire.lines.create!(creator: @other_one, body: "@canal @#{@me.handle} regarde")
    assert_equal 1, Notification.where(recipient: @me).count
  end

  test "le typeahead d'un salon propose @canal en tête" do
    sign_in_as @me
    post switch_hub_path(@hub)

    get mentions_path(campfire_id: @channel.id)
    assert_response :success
    first = css_select("lexxy-prompt-item").first
    assert_includes first.to_html, "@canal"
    assert_includes first.to_html, "prévient tout le canal"
  end
end
