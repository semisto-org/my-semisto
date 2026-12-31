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
    @me = users(:one)
    @hub = @me.memberships.order(:created_at, :id).first.hub
    @me.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @me, hub: @hub).update!(role: "admin")
    @me.update!(full_name: "Michael Brasseur")

    @other_one = User.create!(email_address: "mohammad-872@terranova.test",
                          password: "password-872-1234", full_name: "Mohammad Weberling")
    Membership.create!(user: @other_one, hub: @hub, role: "member")

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @me)
    [ @me, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @me)
    @topic = Recording.compose!(bucket: @project, creator: @other_one, parent: board.root_recording,
                                recordable: Message.new, title: "Point météo de la semaine")

    # Trois notifications NON LUES, bien réelles.
    @notifs = 3.times.map do |i|
      Notification.create!(recipient: @me, actor: @other_one, recording: @topic,
                           kind: "comment", hub: @hub, created_at: (i + 1).minutes.ago)
    end

    # Une conversation avec des messages non lus.
    @conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    @conv.ping_messages.create!(creator: @other_one, body: "Tu as vu le devis ?")
  end

  def opens_bar
    visit root_path(ancienne: 1)
    # Les pings ont quitté la barre (Messagerie, 2026-10-05) : on l'ouvre par
    # le lanceur de l'en-tête.
    js_click "[data-testid=cadre-notifications]"
    assert_selector "[data-testid=notif-section-new-for-you]", wait: SERVER_WAIT
  end

  # Le survol RÉEL : `mouseenter` en capture, c'est exactement l'événement que
  # Turbo écoute pour son préchargement.
  def hover_over(selector)
    page.execute_script(<<~JS, find(selector, visible: :all))
      arguments[0].dispatchEvent(new MouseEvent("mouseenter", { bubbles: false, cancelable: true }))
    JS
  end

  test "survoler une notification non lue ne la fait pas disparaître" do
    sign_in_as @me
    opens_bar

    target = @notifs.first
    id = "##{ActionView::RecordIdentifier.dom_id(target)}"
    assert_selector id, visible: :all

    hover_over "#{id} a"
    # On laisse au préchargement le temps de partir ET à la diffusion celui de
    # revenir : un test qui n'attend pas ne verrait jamais le défaut.
    sleep 2

    assert page.has_selector?(id, visible: :all, wait: 0),
           "la notification a disparu sous le curseur — c'est le défaut de #872"
    assert_not target.reload.read?, "survoler n'est pas lire : la notification reste non lue"
  end
end
