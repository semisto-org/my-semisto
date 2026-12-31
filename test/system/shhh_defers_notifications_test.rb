require "application_system_test_case"

# #794 — « Chut… » met les alertes en pause au lieu de jeter les notifications.
# L'écran doit le dire : la rangée du bas annonce « Alertes en pause », et ce qui
# est arrivé pendant le silence est là, non lu, quand on ouvre la sidebar.
# Source des captures de la PR.
class ShhhDefersNotificationsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    [ @user, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @other_one, parent: board,
                                  recordable: Message.new, title: "Rotation des cultures 2027")
  end

  test "pendant le silence les notifications s'accumulent, et la rangée du bas le dit" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    # Silence posé depuis la sidebar elle-même. Le bouton recharge la page
    # (`redirect_back`) — on attend le message de confirmation avant de lire
    # l'état en base, sinon on interroge la base avant que le POST ait abouti.
    js_click "[data-testid=cadre-notifications]"
    js_click "[data-testid=notif-silence]"
    assert_text I18n.t("flash.notifications.silenced")
    assert @user.reload.notifications_silenced?

    # Ce qui arrive PENDANT le silence est créé — c'est tout l'objet de #794.
    @message.notify!(kind: "comment", actor: @other_one, recipients: [ @user ])
    assert_equal 1, Notification.where(recipient: @user).count

    visit root_path(ancienne: 1)
    js_click "[data-testid=cadre-notifications]"
    assert_selector "[data-testid=notif-unsilence]", text: I18n.t("ui.silence_actif")
    assert_text "Rotation des cultures 2027"
    screenshot_fullpage("794-sidebar-silence-actif")

    # Lever le silence : la notification est toujours là, non lue.
    js_click "[data-testid=notif-unsilence]"
    assert_text I18n.t("flash.notifications.unsilenced")
    assert_not @user.reload.notifications_silenced?
    assert Notification.where(recipient: @user).first.unread?
  end
end
