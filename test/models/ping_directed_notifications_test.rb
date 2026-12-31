require "test_helper"

# ISC-66 — un ping est le canal DIRIGÉ : l'envoyer interrompt ses destinataires
# immédiatement. C'est l'exact opposé du Campfire, qui coalesce (ISC-18/44).
# Les garde-fous sociaux du pipeline calme s'appliquent quand même : mute,
# « Shhh… », heures calmes, préférence push.
class PingDirectedNotificationsTest < ActiveSupport::TestCase
  include WebPushTestHelper

  setup do
    @hub = hubs(:wallonie)
    @one = users(:one)
    @two = users(:two)
    [ @one, @two ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
  end

  def send_message(from: @one, body: "Tu passes à la pépinière demain ?")
    @conversation.ping_messages.create!(creator: from, body: body)
  end

  test "sending a ping pushes to the recipient immediately" do
    pushes = capturing_pushes { send_message }

    assert_equal [ @two ], pushed_users(pushes)
    push = pushes.first
    assert_includes push[:body], @one.display_name
    assert_includes push[:body], "pépinière"
    # 2026-10-05 — le push mène à la conversation dans la Messagerie.
    assert_equal MessagingHub::Links.direct(@conversation), push[:path]
  end

  test "the author is never pushed their own ping" do
    pushes = capturing_pushes { send_message }

    assert_not_includes pushed_users(pushes), @one
  end

  # ISC-66 vs ISC-197 — « Shhh… » coupe tout, y compris le canal le plus dirigé.
  test "a silenced recipient is not interrupted" do
    @two.update!(notifications_silenced_at: Time.current)

    assert_empty capturing_pushes { send_message }
  end

  # ISC-44 — muter quelqu'un le rend inaudible sur tous les canaux.
  test "a muted sender does not reach the recipient" do
    Mute.create!(muter: @two, muted: @one)

    assert_empty capturing_pushes { send_message }
  end

  test "a recipient who turned push off is not pushed" do
    @two.update!(web_push_enabled: false)

    assert_empty capturing_pushes { send_message }
  end

  test "quiet hours suspend the interruption" do
    @two.update!(
      quiet_hours_enabled: true,
      quiet_hours_days: (0..6).to_a,
      quiet_hours_start: Time.zone.parse("00:00"),
      quiet_hours_end: Time.zone.parse("23:59")
    )

    assert_empty capturing_pushes { send_message }
  end

  # ISC-81/82 — Nova est convoquée, pas notifiée : aucun push ne part vers elle,
  # et ses propres réponses n'interrompent personne comme le ferait un humain.
  test "Nova is never a push recipient" do
    nova = User.nova
    group = PingConversation.one_on_one(hub: @hub, users: [ @one, @two, nova ])

    pushes = capturing_pushes do
      group.ping_messages.create!(creator: @one, body: "@nova un rappel stp")
    end

    assert_not_includes pushed_users(pushes), nova
    assert_includes pushed_users(pushes), @two
  end

  # ISC-65 — un message qui ne porte qu'un fichier reste notifiable : le corps du
  # push l'annonce sans jamais divulguer le contenu du fichier.
  test "an attachment-only message pushes a safe excerpt" do
    message = @conversation.ping_messages.new(creator: @one)
    message.files.attach(
      io: StringIO.new("compte-rendu confidentiel"),
      filename: "notes.txt",
      content_type: "text/plain"
    )

    pushes = capturing_pushes { message.save! }

    assert_equal [ @two ], pushed_users(pushes)
    assert_not_includes pushes.first[:body], "confidentiel"
  end

  # ISC-75 — un ping ne franchit pas la frontière du hub : un membre d'un autre
  # hub n'est jamais participant, donc jamais poussé.
  test "no push crosses hub boundaries" do
    outsider = User.create!(email_address: "outsider@terranova.test", password: "password-outsider-1", full_name: "Dehors")
    Membership.create!(user: outsider, hub: hubs(:catalunya), role: "member")

    pushes = capturing_pushes { send_message }

    assert_not_includes pushed_users(pushes), outsider
  end
end
