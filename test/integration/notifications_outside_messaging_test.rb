require "test_helper"

# Michael, 2026-11-02 : « Dans le panneau des notifications, n'affiche plus les
# notifications de messages dans la messagerie. La petite boule rouge sur
# "Messagerie" est suffisante. »
#
# Ce banc garde la règle : les notifications nées d'un salon (ligne, citation,
# boost d'une ligne) et le boost d'un message direct n'entrent ni dans le
# panneau, ni dans son compteur, ni dans la cloche. Elles NAISSENT toujours
# (push, résumé, API) ; la boule « Messagerie » de la My Bar reste allumée.
class NotificationsOutsideMessagingTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @me
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @other_one)
    @projet.project_memberships.create!(user: @other_one)
    @projet.project_memberships.create!(user: @me).update_column(:created_at, 2.days.ago)
    tool = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @other_one)
    @channel = tool.root_recording
  end

  def channel_row!
    @channel.recordable.lines.create!(creator: @other_one, body: "Coucou @tout le monde")
  end

  def ping_boost!
    Notification.create!(recipient: @me, actor: @other_one, kind: "boost", hub: @hub, recording: nil)
  end

  def ordinary_notification!
    Notification.create!(recipient: @me, hub: @hub, kind: "hub_export_ready")
  end

  test "une ligne de salon crée bien sa notification, mais le panneau ne la montre pas" do
    assert_difference -> { Notification.where(recipient: @me).count }, 1 do
      channel_row!
    end
    note = Notification.where(recipient: @me).last
    assert note.messaging?, "prémisse : c'est un message de la Messagerie"

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-item]", 0
  end

  test "le boost d'un message direct n'entre pas dans le panneau" do
    ping_boost!

    get panneau_notifications_path
    assert_select "[data-testid=notif-item]", 0
  end

  test "une notification ordinaire reste dans le panneau, à côté d'un message masqué" do
    channel_row!
    ping_boost!
    ordinary = ordinary_notification!

    get panneau_notifications_path
    assert_select "[data-testid=notif-item]", 1
    assert_select "##{ActionView::RecordIdentifier.dom_id(ordinary)}", 1
  end

  test "la cloche ne s'allume pas pour un message, la boule Messagerie si" do
    channel_row!

    assert_equal 0, Notification.unread_count_for(@me)
    get root_path(ancienne: 1)
    assert_select "[data-testid=notif-launcher-dot]", 0
    assert_select "[data-testid=my-bar-pings-badge]", text: "1"

    ordinary_notification!
    assert_equal 1, Notification.unread_count_for(@me)
    get root_path(ancienne: 1)
    assert_select "[data-testid=notif-launcher-dot]", 1
  end

  test "l'historique (même rendu de ligne que la sidebar) ne liste pas non plus les messages" do
    channel_row!
    ping_boost!

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-item]", 0
    get "/api/v1/my/notifications/history"
    assert_response :success
    assert_equal 0, JSON.parse(response.body)["notifications_history"].values_at("nouveautes", "precedentes").flatten.size
  end

  test "outside_messaging garde les notifications sans recording qui ne sont pas des boosts" do
    ordinary = ordinary_notification!
    boost = ping_boost!

    ids = Notification.where(recipient: @me).outside_messaging.pluck(:id)
    assert_includes ids, ordinary.id
    assert_not_includes ids, boost.id
  end
end
