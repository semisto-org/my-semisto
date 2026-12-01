require "application_system_test_case"

# #872 — « dès que je mets le curseur dessus ils disparaissent, sans que j'aie eu
# le temps de les lire » (Mohammad, rapporté le 2026-08-24).
#
# REPRODUCTION AVANT CORRECTION. Le geste est un vrai `mouseenter` sur la ligne,
# et l'oracle est la PRÉSENCE de la ligne après le survol — pas une navigation.
# L'état non lu est construit pour de bon : sans lui, il n'y a rien à voir
# disparaître.
class SidebarHoverDisappearTest < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @hub = @moi.memberships.order(:created_at, :id).first.hub
    @moi.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    @moi.update!(full_name: "Michael Brasseur")

    @autre = User.create!(email_address: "mohammad-872@terranova.test",
                          password: "password-872-1234", full_name: "Mohammad Weberling")
    Membership.create!(user: @autre, hub: @hub, role: "member")

    @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
    [ @moi, @autre ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @moi)
    @sujet = Recording.compose!(bucket: @projet, creator: @autre, parent: board.root_recording,
                                recordable: Message.new, title: "Point météo de la semaine")

    # Trois notifications NON LUES, bien réelles.
    @notifs = 3.times.map do |i|
      Notification.create!(recipient: @moi, actor: @autre, recording: @sujet,
                           kind: "comment", hub: @hub, created_at: (i + 1).minutes.ago)
    end

    # Une conversation avec des messages non lus.
    @conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    @conv.ping_messages.create!(creator: @autre, body: "Tu as vu le devis ?")
  end

  def ouvre_la_barre
    visit root_path
    # Les pings ont quitté la barre (Messagerie, 2026-10-05) : on l'ouvre par
    # le lanceur de l'en-tête.
    js_click "[data-testid=cadre-notifications]"
    assert_selector "[data-testid=notif-section-new-for-you]", wait: ATTENTE_SERVEUR
  end

  # Le survol RÉEL : `mouseenter` en capture, c'est exactement l'événement que
  # Turbo écoute pour son préchargement.
  def survole(selector)
    page.execute_script(<<~JS, find(selector, visible: :all))
      arguments[0].dispatchEvent(new MouseEvent("mouseenter", { bubbles: false, cancelable: true }))
    JS
  end

  test "survoler une notification non lue ne la fait pas disparaître" do
    sign_in_as @moi
    ouvre_la_barre

    cible = @notifs.first
    id = "##{ActionView::RecordIdentifier.dom_id(cible)}"
    assert_selector id, visible: :all

    survole "#{id} a"
    # On laisse au préchargement le temps de partir ET à la diffusion celui de
    # revenir : un test qui n'attend pas ne verrait jamais le défaut.
    sleep 2

    assert page.has_selector?(id, visible: :all, wait: 0),
           "la notification a disparu sous le curseur — c'est le défaut de #872"
    assert_not cible.reload.read?, "survoler n'est pas lire : la notification reste non lue"
  end

  test "survoler une conversation de la Messagerie ne la marque pas lue" do
    sign_in_as @moi
    visit messagerie_path
    assert_selector "[data-testid=messagerie-direct][data-unread='1']", wait: ATTENTE_SERVEUR

    survole "[data-testid=messagerie-direct]"
    sleep 2

    assert @conv.reload.unread_for?(@moi),
           "survoler une ligne n'ouvre pas la conversation — elle reste non lue"
    assert page.has_selector?("[data-testid=messagerie-direct] [data-testid=messagerie-non-lus]", wait: 0),
           "…et son compte de non-lus tient"
  end
end
