require "test_helper"

# « @canal » (Michael, 2026-10-26) — dans la Messagerie, comme le @channel de
# Slack : prévient TOUS les membres du canal, d'une voix de mention. Un canal en
# sourdine ne se fait pas réveiller par @canal ; une citation nominative, si.
class MentionCanalTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    @troisieme = User.create!(email_address: "troisieme@example.org", password: "secret-1234", first_name: "Tiers", last_name: "Membre")
    [ @moi, @autre, @troisieme ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @autre)
    [ @autre, @moi, @troisieme ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    @salon = @projet.tools.find_by(kind: "campfire")&.root_recording ||
             @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    # Personne n'est abonné : seul @canal peut prévenir.
    @salon.subscriptions.delete_all
    @salon.recordable.update_column(:last_activity_at, 1.minute.ago) # pas de réveil (#795)
  end

  def campfire = @salon.recordable

  def mentions_pour(user) = Notification.where(recipient: user, kind: "mention")

  test "@canal prévient chaque membre du canal, sauf l'auteur" do
    campfire.lines.create!(creator: @autre, body: "@canal réunion demain à 9 h")

    assert mentions_pour(@moi).exists?
    assert mentions_pour(@troisieme).exists?
    assert_not Notification.where(recipient: @autre).exists?, "l'auteur ne se prévient pas"
  end

  test "@channel marche aussi, @canalisation non" do
    campfire.lines.create!(creator: @autre, body: "@channel on y va")
    assert mentions_pour(@moi).exists?

    Notification.delete_all
    campfire.lines.create!(creator: @autre, body: "La @canalisation est bouchée, et mon@canal non plus")
    assert_not mentions_pour(@moi).exists?
  end

  test "un canal en sourdine n'est pas réveillé par @canal, une citation nominative si" do
    ChannelMute.mute!(@moi, campfire)

    campfire.lines.create!(creator: @autre, body: "@canal tout le monde ?")
    assert_not Notification.where(recipient: @moi).exists?, "la sourdine tient face à @canal"
    assert mentions_pour(@troisieme).exists?

    campfire.lines.create!(creator: @autre, body: "@canal et surtout @#{@moi.handle}")
    assert mentions_pour(@moi).exists?, "une citation nominative passe la sourdine"
  end

  test "une seule notification par personne quand @canal et une citation se croisent" do
    campfire.lines.create!(creator: @autre, body: "@canal @#{@moi.handle} regarde")
    assert_equal 1, Notification.where(recipient: @moi).count
  end

  test "le corps riche surligne @canal" do
    sign_in_as @moi
    post switch_hub_path(@hub)
    campfire.lines.create!(creator: @autre, rich_body: "<p>Bonjour @canal !</p>")

    get messagerie_salon_path(@salon)
    assert_select "[data-testid=mention-canal]", text: "@canal"
  end

  test "le typeahead d'un salon propose @canal en tête" do
    sign_in_as @moi
    post switch_hub_path(@hub)

    get mentions_path(campfire_id: @salon.id)
    assert_response :success
    premier = css_select("lexxy-prompt-item").first
    assert_includes premier.to_html, "@canal"
    assert_includes premier.to_html, "prévient tout le canal"
  end
end
