require "test_helper"

# #1262 — ISC-1324. EN DIRECT, SANS RECHARGER.
#
# Le flux `(destinataire, hub, :notifications)` existe depuis #804 et porte,
# depuis #1261, le lanceur d'en-tête ET la boule de la My Bar. Une ligne de
# salon l'emprunte plutôt que d'ouvrir un second canal — deux abonnements, deux
# signatures et deux vérités possibles à l'écran.
#
# Le point délicat : un compteur dont la valeur dépend de la personne ne peut
# pas être diffusé une fois pour tout le monde. On diffuse PAR MEMBRE DU PROJET,
# et ce banc le prouve dans les deux sens — ce qui part chez l'un, et ce qui ne
# part pas chez l'autre.
class CampfireUnreadRealtimeTest < ActionDispatch::IntegrationTest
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
    @projet = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @autre)
    [ @moi, @autre ].each do |u|
      @projet.project_memberships.create!(user: u).update_column(:created_at, 2.days.ago)
    end
    outil = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre)
    outil.update!(settings: { "auto_subscribe" => false })
    # Le décor de l'issue : membre du projet, PAS abonné au salon. Sans ça, la
    # `Notification` d'abonnement diffuserait elle aussi et l'on ne saurait plus
    # qui a parlé.
    @chat = outil.root_recording
    @chat.subscriptions.destroy_all
  end

  # Le flux RÉEL sur lequel Turbo diffuse, obtenu comme Turbo lui-même — le
  # recopier à la main ferait passer le test le jour où Turbo changerait sa
  # forme. Même méthode que `unread_realtime_test`.
  def flux(user, hub = @hub)
    Turbo::StreamsChannel.send(:stream_name_from, [ user, hub, :notifications ])
  end

  def charge_de(diffusions) = diffusions.last.to_s

  def ligne(auteur: @autre, corps: "Une ligne")
    @chat.recordable.lines.create!(creator: auteur, body: corps)
  end

  test "une ligne de salon rafraîchit le compteur des MEMBRES du projet" do
    diffusions = capture_broadcasts(flux(@moi)) { ligne }

    assert_equal 1, diffusions.size
    charge = charge_de(diffusions)
    assert_includes charge, "notifications_launcher", "le lanceur d'en-tête"
    # 2026-11-02 : un salon n'allume plus la cloche ; la boule Messagerie le dit.
    assert_not_includes charge, "notif-launcher-dot", "…mais il reste ÉTEINT"
    assert_includes charge, "my-bar-pings-badge", "…la boule Messagerie, elle, s'allume"
  end

  test "l'AUTEUR ne reçoit rien — sa propre ligne ne lui est pas non lue" do
    assert_no_broadcasts flux(@autre) do
      ligne(auteur: @autre)
    end
  end

  test "un membre du HUB qui n'est pas membre du PROJET ne reçoit rien" do
    passant = User.create!(full_name: "Passante", email_address: "passante-#{SecureRandom.hex(3)}@example.org",
                           password: "secret1234")
    Membership.create!(user: passant, hub: @hub, role: "member")

    assert_no_broadcasts flux(passant) { ligne }
  end

  test "le flux visé est celui du HUB du projet, jamais un autre" do
    assert_no_broadcasts flux(@moi, @ailleurs) { ligne }
  end

  # ISC-1324, second temps : LIRE éteint la pastille dans les AUTRES onglets.
  # Sans cette diffusion, un salon lu ici resterait « nouveau » là-bas jusqu'au
  # prochain rechargement — une pastille qui redemande une attention déjà donnée.
  test "ouvrir le salon rediffuse le compteur à la personne qui lit" do
    ligne
    sign_in_as @moi
    post switch_hub_path(@hub)

    diffusions = capture_broadcasts(flux(@moi)) { get messagerie_salon_path(@chat) }

    assert_equal 1, diffusions.size
    assert_not_includes charge_de(diffusions), "notif-launcher-dot",
      "le compteur rediffusé doit être ÉTEINT : on vient de lire"
  end

  test "le PATCH de re-pose rediffuse lui aussi" do
    sign_in_as @moi
    post switch_hub_path(@hub)
    get messagerie_salon_path(@chat)
    ligne

    diffusions = capture_broadcasts(flux(@moi)) { patch read_campfire_path(@chat) }

    assert_equal 1, diffusions.size
    assert_not_includes charge_de(diffusions), "notif-launcher-dot"
  end
end
