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

  def corps_page
    get messagerie_ping_path(@conv)
    assert_response :success
    response.body
  end

  # ── LE TEST CENTRAL : les deux surfaces disent la MÊME chose ───────────────

  test "le contexte de réponse est rendu dans la Messagerie" do
    [ [ "vue complète", corps_page ] ].each do |nom, corps|
      assert_match(/ping-reply-quote/, corps, "#{nom} : la citation doit être rendue")
      assert_match(/Mohammad/, corps, "#{nom} : l'auteur du message cité")
      assert_match(/Pour ma to-do liste/, corps, "#{nom} : le message d'origine, visible dans la citation")
    end
  end

  # ── LA TRONCATURE, et la porte pour remonter ──────────────────────────────

  # ── Ce qui ne doit pas régresser ──────────────────────────────────────────

  test "envoyer une réponse continue de poser reply_to_id" do
    assert_difference -> { @conv.ping_messages.count }, 1 do
      post ping_ping_messages_path(@conv),
           params: { ping_message: { body: "Je regarde", reply_to_id: @origine.id } }
    end
    assert_equal @origine.id, @conv.ping_messages.order(:created_at).last.reply_to_id
  end

  test "« Répondre » du menu vise le message dans la Messagerie React" do
    get messagerie_ping_path(@conv)
    attendu = Messagerie::Liens.direct(@conv, message: @origine.id)
    assert_select "a[data-testid=ping-reply][href=?]", attendu
  end

  test "l'en-tête d'un message direct ne propose plus « Voir tous les fichiers »" do
    get messagerie_ping_path(@conv)
    assert_select "[data-testid=messagerie-lien-outil]", count: 0
  end

  test "un message SANS réponse ne porte pas de citation" do
    simple = poste(@autre, "Message tout seul")
    assert_nil simple.reply_to

    get messagerie_ping_path(@conv)
    # Autant de citations que de messages qui répondent — pas une de plus.
    attendues = @conv.ping_messages.where.not(reply_to_id: nil).count
    assert_select "[data-testid=ping-reply-quote]", attendues
  end
end
