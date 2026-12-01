require "test_helper"

# ISC-64 — temps réel : un message apparaît instantanément chez tous les
# participants, et une édition ou une suppression se reflète « pour tout le
# monde » (ISC-68) sans rechargement.
class PingRealtimeTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @one = users(:one)
    @two = users(:two)
    [ @one, @two ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    # Turbo diffuse sur le GID signé de l'objet (`to_gid_param`), PAS sur le
    # `broadcasting_for` d'ActionCable qui, lui, préfixe par le nom du channel.
    @stream = @conversation.to_gid_param
  end

  # #868 — DEUX SURFACES, DEUX DIFFUSIONS. On n'assert plus un COMPTE : un
  # compte ne dit pas laquelle des deux surfaces est servie, et il tombait au
  # premier ajout. On assert ce qui doit être VRAI — chaque surface reçoit son
  # action, sur sa cible, avec son partiel.
  # Les charges collectées par le helper sont ENCODÉES (le coder d'ActionCable
  # sérialise en JSON avant de les poser sur le flux) : sans le décodage, une
  # regex sur `target="…"` ne rencontre que des guillemets échappés et échoue en
  # affirmant le contraire de ce que dit la charge.
  def diffusions(&bloc)
    avant = broadcasts(@stream).size
    bloc.call
    broadcasts(@stream).drop(avant).map { |charge| ActiveSupport::JSON.decode(charge) }
  end

  test "posting a message serves BOTH surfaces: the full page and the sidebar panel" do
    charges = diffusions { @conversation.ping_messages.create!(creator: @one, body: "coucou") }
    tout = charges.join

    # La page pleine : prepend (son fil est en `column-reverse`).
    assert_match(/action="prepend"[^>]*target="ping_messages"/, tout)
    # Le panneau de la sidebar : append (son fil est en ordre naturel). C'est
    # CETTE diffusion qui n'existait pas — la sidebar restait muette.
    assert_match(/action="append"[^>]*target="sidebar_ping_messages"/, tout)
    # Et les deux états vides se retirent, chacun sur sa surface.
    assert_match(/action="remove"[^>]*target="ping_empty"/, tout)
    assert_match(/action="remove"[^>]*target="sidebar_ping_empty"/, tout)
  end

  test "editing a message rebroadcasts it on BOTH surfaces so every participant sees the edit" do
    message = @conversation.ping_messages.create!(creator: @one, body: "premier jet")

    tout = diffusions { message.update!(body: "version corrigée") }.join
    assert_match(/action="replace"[^>]*target="ping_message_#{message.id}"/, tout)
    assert_match(/action="replace"[^>]*target="sidebar_ping_message_#{message.id}"/, tout)
    # Le préfixe n'est pas cosmétique : les deux copies coexistent dans le même
    # document dès qu'on ouvre le panneau depuis la page pleine.
    assert_equal 2, tout.scan(/action="replace"/).size
  end

  # ISC-68 — « disparaît pour tout le monde » : la suppression doit voyager, pas
  # seulement retirer la ligne chez l'auteur — et sur les DEUX surfaces, sinon le
  # panneau garderait à l'écran un message effacé.
  test "deleting a message broadcasts its removal on BOTH surfaces" do
    message = @conversation.ping_messages.create!(creator: @one, body: "oups")

    tout = diffusions { message.destroy! }.join
    assert_match(/action="remove"[^>]*target="ping_message_#{message.id}"/, tout)
    assert_match(/action="remove"[^>]*target="sidebar_ping_message_#{message.id}"/, tout)
  end

  # Le flux est celui de la conversation : un ping ne diffuse jamais dans un autre.
  test "a message never broadcasts on another conversation's stream" do
    third = User.create!(email_address: "third-realtime@terranova.test", password: "password-third-1", full_name: "Tiers")
    Membership.create!(user: third, hub: @hub, role: "member")
    other = PingConversation.one_on_one(hub: @hub, users: [ @one, third ])
    other_stream = other.to_gid_param

    assert_no_broadcasts(other_stream) do
      @conversation.ping_messages.create!(creator: @one, body: "réservé à ce fil")
    end
  end
end
