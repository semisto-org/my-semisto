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
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @me
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @me)
    [ @me, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @me)
    @topic = Recording.compose!(bucket: @project, creator: @other_one, parent: board.root_recording,
                                recordable: Message.new, title: "Point météo")
    @notif = Notification.create!(recipient: @me, actor: @other_one, recording: @topic,
                                  kind: "comment", hub: @hub)
  end

  # ── Une notification ───────────────────────────────────────────────────────

  test "précharger une notification ne la marque PAS lue" do
    [ TURBO, BROWSER ].each do |headers|
      @notif.update!(read_at: nil)
      get open_notification_path(@notif), headers: headers
      assert_not @notif.reload.read?, "préchargée avec #{headers.keys.first}, elle reste non lue"
    end
  end

  test "SUIVRE une notification la marque toujours lue — la correction ne fige rien" do
    get open_notification_path(@notif)
    assert_response :redirect
    assert @notif.reload.read?, "le clic réel doit continuer de consommer la notification"
  end
end
