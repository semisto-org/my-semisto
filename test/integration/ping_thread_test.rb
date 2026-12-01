require "test_helper"

# #889 — LE CONTEXTE DE RÉPONSE, sur les DEUX surfaces d'un ping.
#
# Michael, 2026-08-24 : « j'ai répondu à un message de Mohammad, et je ne vois
# pas son message d'origine dans la version "sidebar" du ping ».
#
# Le décor porte le cas RÉEL : une conversation d'une dizaine de messages, dont
# un message de quelqu'un d'autre auquel on répond. Un décor à deux messages ne
# traverse pas la situation — ni la citation, ni la troncature.
class PingThreadTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @moi.update!(full_name: "Michael Brasseur")
    @autre.update!(full_name: "Mohammad Weberling")
    sign_in_as @moi
    post switch_hub_path(@hub)
    @conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])

    # Le message D'ORIGINE, celui de Mohammad.
    @origine = poste(@autre, "Pour ma to-do liste, dès que j'ai fait click sur une tâche la liste a disparu")
    8.times { |i| poste(@autre, "Message intermédiaire #{i}") }
    # …et MA réponse, qui le cite.
    @reponse = poste(@moi, "Ok en effet, bug à régler !", reply_to: @origine)
  end

  def poste(auteur, corps, reply_to: nil)
    @conv.ping_messages.create!(creator: auteur, body: corps, reply_to: reply_to)
  end

  def corps_sidebar
    get quick_reply_ping_path(@conv)
    assert_response :success
    response.body
  end

  def corps_page
    get ping_path(@conv)
    assert_response :success
    response.body
  end

  # ── LE TEST CENTRAL : les deux surfaces disent la MÊME chose ───────────────

  test "le contexte de réponse est rendu dans la sidebar ET en vue complète" do
    [ [ "sidebar", corps_sidebar ], [ "vue complète", corps_page ] ].each do |nom, corps|
      assert_match(/ping-reply-quote/, corps, "#{nom} : la citation doit être rendue")
      assert_match(/Mohammad/, corps, "#{nom} : l'auteur du message cité")
      assert_match(/Pour ma to-do liste/, corps, "#{nom} : le message d'origine, visible dans la citation")
    end
  end

  test "la citation MÈNE au message cité, sur les deux surfaces" do
    ancre = "##{ActionView::RecordIdentifier.dom_id(@origine)}"
    get ping_path(@conv)
    assert_select "[data-testid=ping-reply-quote][href=?]", ancre, 1, "vue complète"

    get quick_reply_ping_path(@conv)
    # Dans la sidebar, le fil porte des id PRÉFIXÉS (`sidebar_ping_message_…`) :
    # les deux surfaces peuvent afficher la même conversation dans le même
    # document, et une ancre nue en toucherait deux.
    assert_select "[data-testid=ping-reply-quote][href=?]", "#sidebar_ping_message_#{@origine.id}", 1, "sidebar"
  end

  # ── LA TRONCATURE, et la porte pour remonter ──────────────────────────────

  test "un fil plus long que la fenêtre offre de remonter SANS quitter la sidebar" do
    35.times { |i| poste(@autre, "Bavardage #{i}") }

    get quick_reply_ping_path(@conv)
    assert_select "[data-testid=sidebar-ping-message]", 30, "la fenêtre par défaut"
    assert_select "[data-testid=sidebar-older]", 1, "…et une porte pour remonter"

    # Elle reste DANS la sidebar : même cadre Turbo, pas une navigation.
    assert_select "[data-testid=sidebar-older][data-turbo-frame=?]", "ping_quick_reply", 1
  end

  test "remonter élargit la fenêtre, dans le même panneau" do
    35.times { |i| poste(@autre, "Bavardage #{i}") }

    get quick_reply_ping_path(@conv, window: 60)
    assert_response :success
    assert_select "turbo-frame#ping_quick_reply", 1, "on est toujours dans le panneau"
    assert_select "[data-testid=sidebar-ping-message]", 45, "toute la conversation tient désormais"
    assert_select "[data-testid=sidebar-older]", 0, "…et la porte disparaît quand il n'y a plus rien au-dessus"
  end

  # La borne haute, MESURÉE.
  #
  # La première écriture de ce test assertait `maximum: 200` sur un décor de dix
  # messages : il passait que la borne existe ou non. Vérifié par mutation — en
  # retirant `SIDEBAR_WINDOW_MAX` du calcul, il restait vert.
  #
  # Pour qu'il morde, le décor doit DÉPASSER la borne. On en pose donc 210 et on
  # attend exactement 200 : ni 210 (pas de borne), ni 30 (borne ignorée au profit
  # du défaut).
  test "une fenêtre forgée est BORNÉE, pas seulement acceptée" do
    210.times { |i| poste(@autre, "Remplissage #{i}") }

    get quick_reply_ping_path(@conv, window: 99_999)
    assert_response :success

    rendus = css_select("[data-testid=sidebar-ping-message]").size
    assert_equal PingsController::SIDEBAR_WINDOW_MAX, rendus,
      "un `window` géant doit être ramené à la borne : #{rendus} lignes rendues"
  end

  # ── Ce qui ne doit pas régresser ──────────────────────────────────────────

  test "envoyer une réponse continue de poser reply_to_id" do
    assert_difference -> { @conv.ping_messages.count }, 1 do
      post ping_ping_messages_path(@conv),
           params: { ping_message: { body: "Je regarde", reply_to_id: @origine.id } }
    end
    assert_equal @origine.id, @conv.ping_messages.order(:created_at).last.reply_to_id
  end

  test "un message SANS réponse ne porte pas de citation" do
    simple = poste(@autre, "Message tout seul")
    assert_nil simple.reply_to

    get quick_reply_ping_path(@conv)
    # Autant de citations que de messages qui répondent — pas une de plus.
    attendues = @conv.ping_messages.where.not(reply_to_id: nil).count
    assert_select "[data-testid=ping-reply-quote]", attendues
  end
end
