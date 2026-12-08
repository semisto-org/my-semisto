require "test_helper"

# #872 — une requête SPÉCULATIVE ne change rien.
#
# Symptôme rapporté par Mohammad le 2026-08-24 : les pings et notifications de la
# barre latérale « disparaissent dès qu'on met le curseur dessus ». Cause : Turbo 8
# précharge au survol (`mouseenter` → GET, en-tête `X-Sec-Purpose: prefetch`), et
# trois de nos GET mutent — ils marquent lu. Pour une notification, la diffusion
# `remove` de son propre `after_update_commit` retirait alors sa ligne du DOM :
# elle s'effaçait littéralement sous le curseur.
#
# Ces tests couvrent la correction de FOND (le serveur), celle qui protège même
# d'un client qui ne connaît pas `data-turbo-prefetch` : navigateur qui prérend,
# scanner de liens, client mail.
class SpeculativeGetTest < ActionDispatch::IntegrationTest
  # L'en-tête que pose Turbo (JS ne peut pas écrire `Sec-Purpose`, interdit aux
  # scripts) et celui que posent les navigateurs pour leur propre spéculation.
  TURBO    = { "X-Sec-Purpose" => "prefetch" }.freeze
  BROWSER  = { "Sec-Purpose" => "prefetch;anonymous-client-ip" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @moi
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
    [ @moi, @autre ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @moi)
    @sujet = Recording.compose!(bucket: @projet, creator: @autre, parent: board.root_recording,
                                recordable: Message.new, title: "Point météo")
    @notif = Notification.create!(recipient: @moi, actor: @autre, recording: @sujet,
                                  kind: "comment", hub: @hub)

    @conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    @conv.ping_messages.create!(creator: @autre, body: "Tu as vu le devis ?")
  end

  # ── Une notification ───────────────────────────────────────────────────────

  test "précharger une notification ne la marque PAS lue" do
    [ TURBO, BROWSER ].each do |entetes|
      @notif.update!(read_at: nil)
      get open_notification_path(@notif), headers: entetes
      assert_not @notif.reload.read?, "préchargée avec #{entetes.keys.first}, elle reste non lue"
    end
  end

  test "SUIVRE une notification la marque toujours lue — la correction ne fige rien" do
    get open_notification_path(@notif)
    assert_response :redirect
    assert @notif.reload.read?, "le clic réel doit continuer de consommer la notification"
  end

  # ── Une conversation de ping ───────────────────────────────────────────────

  test "précharger le panneau d'une conversation ne la marque PAS lue" do
    [ TURBO, BROWSER ].each do |entetes|
      @conv.ping_participants.where(user: @moi).update_all(last_read_at: nil)
      get quick_reply_ping_path(@conv), headers: entetes
      assert_response :success
      assert @conv.reload.unread_for?(@moi), "préchargé avec #{entetes.keys.first}, le ping reste non lu"
    end
  end

  test "OUVRIR le panneau marque toujours la conversation lue" do
    @conv.ping_participants.where(user: @moi).update_all(last_read_at: nil)
    get quick_reply_ping_path(@conv)
    assert_response :success
    assert_not @conv.reload.unread_for?(@moi)
  end

  test "précharger la page pleine d'un ping ne la marque PAS lue, l'ouvrir si" do
    @conv.ping_participants.where(user: @moi).update_all(last_read_at: nil)
    get messagerie_ping_path(@conv), headers: TURBO
    assert @conv.reload.unread_for?(@moi)

    get messagerie_ping_path(@conv)
    assert_not @conv.reload.unread_for?(@moi)
  end

  # ── Les liens qui mutent disent au client de ne pas les précharger ──────────

  test "les liens de la sidebar qui mutent portent data-turbo-prefetch=false" do
    get panneau_notifications_path
    assert_response :success
    # Les pings ont quitté la barre pour la Messagerie (2026-10-05) : ses liens
    # de conversation portent la même garde.
    assert_select "#{"#" + ActionView::RecordIdentifier.dom_id(@notif)} a[data-turbo-prefetch=false]", 1,
                  "la ligne de notification non plus"

    get messagerie_path
    assert_select "[data-testid=messagerie-direct][data-turbo-prefetch=false]", 1,
                  "ouvrir une conversation la marque lue : pas de préchargement au survol"
  end
end
