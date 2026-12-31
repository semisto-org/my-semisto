require "test_helper"

# #804 — la sidebar Hey! et son badge se mettent à jour SEULS (parité art. 1150).
# Le flux est nommé par (destinataire, hub) et signé par Turbo. Les assertions
# portent sur les Turbo Streams réellement émis, pas sur la présence du code.
class NotificationsRealtimeTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    [ @user, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @recording = Recording.compose!(bucket: @project, creator: @other_one, recordable: MessageBoard.new, title: "Annonces")
  end

  # Le flux RÉEL sur lequel Turbo diffuse (non signé) — la signature n'existe
  # que pour la balise HTML, vérifiée séparément plus bas. `send` parce que
  # `stream_name_from` est privé : c'est le nom que Turbo utilise vraiment, et
  # le recopier à la main ferait passer le test le jour où Turbo le changerait.
  def flow = Turbo::StreamsChannel.send(:stream_name_from, [ @user, @hub, :notifications ])
  def signed_stream = Turbo::StreamsChannel.signed_stream_name([ @user, @hub, :notifications ])

  test "une notification créée pousse l'item ET le badge sur le flux de son destinataire" do
    assert_broadcasts flow, 2 do
      Notification.create!(recipient: @user, actor: @other_one, recording: @recording, kind: "comment")
    end
  end

  # #794 — « Chut… » met les alertes en pause : la notification EXISTE mais ne
  # s'annonce pas. Ni ligne qui surgit dans la sidebar, ni badge qui bondit —
  # c'est la « mise en avant » que le silence coupe, en plus du push.
  test "#794 — pendant « Chut… » rien ne se diffuse, mais la notification existe" do
    @user.silence_notifications!

    assert_no_broadcasts flow do
      assert_difference -> { Notification.where(recipient: @user).count }, 1 do
        Notification.create!(recipient: @user, actor: @other_one, recording: @recording, kind: "comment")
      end
    end
  end

  # Et la levée rattrape les onglets restés ouverts : la liste « Nouveau pour toi »
  # et le badge, qui n'ont rien reçu pendant la pause.
  test "#794 — lever le silence rediffuse la liste et le badge" do
    @user.silence_notifications!
    Notification.create!(recipient: @user, actor: @other_one, recording: @recording, kind: "comment")

    assert_broadcasts flow, 2 do
      delete notifications_silence_path
    end
    assert_not @user.reload.notifications_silenced?
  end

  test "le flux est signé, donc nommé par le couple (utilisateur, hub)" do
    other_stream = Turbo::StreamsChannel.send(:stream_name_from, [ @other_one, @hub, :notifications ])
    assert_not_equal flow, other_stream, "deux personnes ne peuvent pas partager un flux"

    # Rien ne part chez l'autre quand la notification n'est pas pour lui.
    assert_no_broadcasts other_stream do
      Notification.create!(recipient: @user, actor: @other_one, recording: @recording, kind: "comment")
    end
  end

  test "marquer lu retire la ligne et rafraîchit le badge" do
    notification = Notification.create!(recipient: @user, actor: @other_one, recording: @recording, kind: "comment")

    assert_broadcasts flow, 2 do
      patch notification_path(notification), params: { read: "1" }
    end
    assert notification.reload.read?
  end

  # Deux diffusions et pas une : le badge, ET la liste vidée. Sans la seconde,
  # les autres onglets gardaient des lignes « non lues » sous un badge éteint.
  test "« tout marquer lu » diffuse le badge ET la liste vidée malgré update_all" do
    3.times { Notification.create!(recipient: @user, actor: @other_one, recording: @recording, kind: "comment") }

    assert_broadcasts flow, 2 do
      post read_all_notifications_path
    end
    assert_equal 0, Notification.where(recipient: @user, read_at: nil).count
  end

  test "une notification sans hub (recording absent) ne diffuse rien" do
    assert_no_broadcasts flow do
      Notification.create!(recipient: @user, actor: @other_one, recording: nil, kind: "reminder")
    end
  end

  # Le dégradé : le rendu au chargement reste la vérité. La page porte le flux,
  # la liste porte son adresse, et l'état vide s'efface tout seul en CSS.
  test "la page rend le flux signé, la cible de la liste et le badge adressable" do
    Notification.create!(recipient: @user, actor: @other_one, recording: @recording, kind: "comment")
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "turbo-cable-stream-source[signed-stream-name=?]", signed_stream
    assert_select "#notifications_launcher"
    assert_select "[data-testid=notif-launcher-dot]"
    # Vitesse (2026-10-19) — la liste vit dans le corps de la sidebar, chargé à
    # l'ouverture : c'est là qu'elle garde son adresse.
    get panneau_notifications_path
    assert_select "ul#notif_new_for_you_list"
  end

  test "la liste garde son adresse même sans aucune notification" do
    get panneau_notifications_path
    assert_select "ul#notif_new_for_you_list"
    assert_select "ul#notif_new_for_you_list [data-testid=notif-empty]"
  end
end
