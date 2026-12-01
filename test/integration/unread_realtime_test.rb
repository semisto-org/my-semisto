require "test_helper"

# #1261 — ISC-1316. EN DIRECT, SANS RECHARGER.
#
# Le flux `(destinataire, hub, :notifications)` existe depuis #804, signé et
# hub-scopé : personne ne peut s'y abonner à la place d'un autre. Il portait le
# seul lanceur d'en-tête ; il porte désormais la boule de la My Bar, et il sert
# les PINGS — qui ne créent pourtant aucune `Notification` (ISC-66). C'est le
# point délicat de l'issue : un compteur dont la valeur dépend de la personne ne
# peut pas être diffusé une fois pour tout le monde. On diffuse PAR
# DESTINATAIRE, et ces tests le prouvent dans les deux sens — ce qui part chez
# l'un, et ce qui ne part pas chez l'autre.
class UnreadRealtimeTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
  include WebPushTestHelper

  setup do
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      Membership.find_or_create_by!(user: u, hub: @ailleurs) { |m| m.role = "member" }
    end
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
  end

  # Le flux RÉEL sur lequel Turbo diffuse (non signé), obtenu comme le fait
  # Turbo lui-même — le recopier à la main ferait passer le test le jour où
  # Turbo changerait sa forme. Même méthode que `notifications_realtime_test`.
  def flux(user = @moi, hub = @hub)
    Turbo::StreamsChannel.send(:stream_name_from, [ user, hub, :notifications ])
  end

  def charge_de(diffusions) = diffusions.last.to_s

  # ── L'arrivée ──────────────────────────────────────────────────────────────

  test "un ping diffuse LES DEUX surfaces au destinataire, en UN SEUL message" do
    diffusions = capture_broadcasts(flux(@autre)) do
      @conversation.ping_messages.create!(creator: @moi, body: "Tu as deux minutes ?")
    end

    assert_equal 1, diffusions.size,
      "deux messages peuvent arriver séparés — le lanceur et la boule clignoteraient l'un après l'autre"
    charge = charge_de(diffusions)
    assert_includes charge, "notifications_launcher", "le lanceur d'en-tête"
    assert_includes charge, "my_bar_pings", "la boule de la My Bar"
    assert_includes charge, "my-bar-pings-badge", "…et elle est ALLUMÉE"
    # 2026-11-02 : un ping n'allume plus la cloche : la boule Messagerie suffit.
    assert_not_includes charge, "notif-launcher-dot"
  end

  test "la boule diffusée porte le nombre de CE destinataire" do
    3.times { |i| @conversation.ping_messages.create!(creator: @moi, body: "m#{i}") }

    diffusions = capture_broadcasts(flux(@autre)) do
      @conversation.ping_messages.create!(creator: @moi, body: "et de quatre")
    end
    assert_match(/my-bar-pings-badge[^>]*>4</, charge_de(diffusions))
  end

  test "l'AUTEUR ne reçoit rien — son propre message ne lui est pas non lu" do
    assert_no_broadcasts flux(@moi) do
      @conversation.ping_messages.create!(creator: @moi, body: "C'est moi qui parle")
    end
  end

  test "le flux visé est celui du HUB de la conversation, pas un autre" do
    assert_no_broadcasts flux(@autre, @ailleurs) do
      @conversation.ping_messages.create!(creator: @moi, body: "Wallonie seulement")
    end
  end

  # ISC-1317 — « Chut… » suspend l'interruption, pas le décompte. C'est la
  # différence avec une `Notification`, dont `diffuser_arrivee` se tait pendant
  # le silence : ici la boule s'allume, et seul le push est coupé.
  test "« Chut… » n'empêche PAS la boule de s'allumer en direct" do
    @autre.silence_notifications!
    @autre.update!(web_push_enabled: true)

    diffusions = nil
    pushes = capturing_pushes do
      diffusions = capture_broadcasts(flux(@autre)) do
        @conversation.ping_messages.create!(creator: @moi, body: "Pendant le silence")
      end
    end

    assert_equal 1, diffusions.size
    assert_includes charge_de(diffusions), "my-bar-pings-badge"
    assert_equal [], pushed_users(pushes), "aucune interruption, en revanche"
  end

  # ── La lecture ─────────────────────────────────────────────────────────────

  test "ouvrir la conversation dans la barre rediffuse les compteurs, éteints" do
    @conversation.ping_messages.create!(creator: @autre, body: "Coucou")
    sign_in_as @moi
    post switch_hub_path(@hub)

    diffusions = capture_broadcasts(flux(@moi)) do
      get quick_reply_ping_path(@conversation)
    end
    assert_response :success

    assert_equal 1, diffusions.size
    charge = charge_de(diffusions)
    assert_includes charge, "my_bar_pings", "la cible est rediffusée…"
    assert_not_includes charge, "my-bar-pings-badge", "…sans sa boule : il n'y a plus rien à lire"
    assert_not_includes charge, "notif-launcher-dot"
  end

  test "la page pleine rediffuse elle aussi — tous les chemins passent par mark_read_for" do
    @conversation.ping_messages.create!(creator: @autre, body: "Coucou")
    sign_in_as @moi
    post switch_hub_path(@hub)

    diffusions = capture_broadcasts(flux(@moi)) { get ping_path(@conversation) }
    assert_response :success
    assert_equal 1, diffusions.size
  end

  # #872 — survoler n'est pas ouvrir. Turbo 8 précharge au survol ; le serveur
  # refuse de muter sur une requête spéculative, et le nouveau chemin de
  # diffusion ne doit pas rouvrir ce trou par la bande — une boule qui s'éteint
  # au passage de la souris serait exactement le défaut rapporté par Mohammad.
  test "#872 — un PRÉCHARGEMENT ne marque rien lu et ne diffuse rien" do
    @conversation.ping_messages.create!(creator: @autre, body: "Coucou")
    sign_in_as @moi
    post switch_hub_path(@hub)

    assert_no_broadcasts flux(@moi) do
      get quick_reply_ping_path(@conversation), headers: { "X-Sec-Purpose" => "prefetch" }
    end
    assert_response :success
    assert_nil @conversation.ping_participants.find_by(user: @moi).last_read_at
    assert_equal 1, UnreadTally.for(@moi, @hub).pings
  end

  # ── Le dégradé : le rendu au chargement reste la vérité ────────────────────

  test "la page porte les DEUX adresses de la diffusion" do
    sign_in_as @moi
    post switch_hub_path(@hub)
    get root_path

    assert_response :success
    assert_select "#notifications_launcher", 1
    assert_select "#my_bar_pings", 1,
      "sans `id` stable, la boule n'a pas d'adresse et le remplacement n'atterrit nulle part"
    assert_select "turbo-cable-stream-source[signed-stream-name=?]",
      Turbo::StreamsChannel.signed_stream_name([ @moi, @hub, :notifications ])
  end
end
