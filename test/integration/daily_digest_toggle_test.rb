require "test_helper"

# « ✓ Emailing a daily summary » — leur bascule, dans la barre du fil d'activité.
#
# Chez nous le résumé quotidien EXISTAIT : `DigestJob` tourne tous les jours à 8h
# et n'écrit qu'aux utilisateurs dont `daily_digest_enabled` est vrai. Mais
# **aucun écran ne l'allumait** — le flag se posait à la main en console, et le
# code le disait : « aujourd'hui : Michael uniquement ». Un réglage sans
# interrupteur n'est pas un réglage.
class DailyDigestToggleTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @user.update!(daily_digest_enabled: false)
  end

  test "le fil d'activité porte la bascule, et son libellé dit l'état" do
    get activity_feed_path
    assert_response :success

    assert_select "[data-testid=activity-digest-toggle][value=?]", I18n.t("ui.activity_digest_off"), 1

    @user.update!(daily_digest_enabled: true)
    get activity_feed_path
    assert_select "[data-testid=activity-digest-toggle][value=?]", I18n.t("ui.activity_digest_on"), 1
  end

  test "la bascule allume et éteint" do
    patch daily_digest_account_path, params: { enabled: "1" }
    assert @user.reload.daily_digest_enabled?

    patch daily_digest_account_path, params: { enabled: "0" }
    assert_not @user.reload.daily_digest_enabled?
  end

  # LE piège que la route dédiée évite. `update_notifications` recalcule les
  # types sourdinés et les jours travaillés À PARTIR DU FORMULAIRE : un envoi
  # partiel — ce qu'est une bascule isolée — sourdinerait tout et viderait les
  # heures calmes. Un interrupteur ne doit toucher que ce qu'il montre.
  test "la bascule ne touche à rien d'autre" do
    @user.update!(muted_notification_kinds: [], quiet_hours_days: [ 1, 2, 3 ], boost_notifications: true)

    patch daily_digest_account_path, params: { enabled: "1" }
    @user.reload

    assert_empty @user.muted_notification_kinds,
      "passer par `update_notifications` aurait tout sourdiné"
    assert_equal [ 1, 2, 3 ], @user.quiet_hours_days
    assert @user.boost_notifications?
  end

  # Et le réglage se trouve aussi là où on le cherche : les préférences de
  # notification. C'est le seul endroit où l'on va quand on veut « moins de mails ».
  test "le réglage vit aussi dans les préférences de notification" do
    get notifications_account_path
    assert_response :success
    assert_select "[data-testid=notif-daily-digest]", 1
  end

  test "les préférences enregistrent le réglage" do
    patch notifications_account_path, params: { user: { daily_digest_enabled: "1", notify_kinds: [ "comment" ] } }
    assert @user.reload.daily_digest_enabled?
  end

  # Le job existait déjà et n'écrit qu'aux volontaires : la bascule n'a de sens
  # que si ce lien tient.
  test "seul un volontaire reçoit le résumé" do
    autre = users(:two)
    autre.update!(daily_digest_enabled: false)
    @user.update!(daily_digest_enabled: true)

    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: projet, creator: autre, parent: board,
                                 recordable: Message.new, title: "Point")
    Notification.create!(recipient: @user, actor: autre, recording: message, kind: "comment")
    Notification.create!(recipient: autre, actor: @user, recording: message, kind: "comment")

    destinataires = User.where(kind: "human", daily_digest_enabled: true)
                        .where(id: Notification.unread.select(:recipient_id))

    assert_includes destinataires, @user
    assert_not_includes destinataires, autre
  end
end
