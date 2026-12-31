require "test_helper"

# ISC-65 — @mentions structurées dans les pings. Les personnes citables sont les
# PARTICIPANTS de la conversation : un ping est une pièce fermée, mentionner
# quelqu'un du dehors n'aurait pas de destinataire et fuiterait l'existence de la
# conversation (cohérent ISC-75).
class PingMentionsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @one = users(:one)
    @two = users(:two)
    @one.update!(full_name: "Michael Brasseur")
    @two.update!(full_name: "Marie Dupont")
    [ @one, @two ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
  end

  def post_message(body, from: @one)
    @conversation.ping_messages.create!(creator: from, body: body)
  end

  test "mentioning a participant by first name records a mention" do
    message = post_message("@Marie tu peux relire le devis ?")

    assert_equal [ @two ], message.mentions.map(&:mentioned_user)
    assert_equal @one, message.mentions.first.mentioner
  end

  test "mentioning by full name records a mention" do
    assert_equal [ @two ], post_message("merci @Marie Dupont !").mentions.map(&:mentioned_user)
  end

  test "a message without any @ records nothing" do
    assert_empty post_message("on se voit demain").mentions
  end

  # Le piège classique : un préfixe ne doit pas matcher un nom plus long.
  test "a longer name is not matched by a shorter mention" do
    mariette = User.create!(email_address: "mariette@terranova.test", password: "password-mariette-1", full_name: "Mariette Leroy")
    Membership.create!(user: mariette, hub: @hub, role: "member")
    @conversation.add_participant!(mariette)

    mentioned = post_message("@Marie regarde stp").mentions.map(&:mentioned_user)

    assert_equal [ @two ], mentioned
    assert_not_includes mentioned, mariette
  end

  test "an email address in the body is not a mention" do
    assert_empty post_message("écris à marie@example.com").mentions
  end

  # Une pièce fermée : on ne cite que ceux qui sont dans la conversation.
  test "someone outside the conversation cannot be mentioned" do
    outsider = User.create!(email_address: "outsider@terranova.test", password: "password-outsider-2", full_name: "Claire Martin")
    Membership.create!(user: outsider, hub: @hub, role: "member")

    assert_empty post_message("@Claire tu suis ?").mentions
  end

  test "mentioning yourself records nothing" do
    assert_empty post_message("note pour @Michael : rappeler la commune").mentions
  end

  # Le corps est la source de vérité : éditer doit pouvoir retirer une mention.
  test "editing the body resyncs mentions both ways" do
    message = post_message("@Marie un point demain ?")
    assert_equal [ @two ], message.mentions.map(&:mentioned_user)

    message.update!(body: "finalement on se voit lundi")
    assert_empty message.reload.mentions

    message.update!(body: "@Marie finalement lundi")
    assert_equal [ @two ], message.reload.mentions.map(&:mentioned_user)
  end

  test "deleting a message deletes its mentions" do
    message = post_message("@Marie coucou")

    assert_difference -> { Mention.count }, -1 do
      message.destroy!
    end
  end

  # --- #798 : la @mention d'un GROUPE dans un ping ----------------------------
  #
  # Décision (Basecamp, et la seule qui tienne) : l'expansion est bornée aux
  # PARTICIPANTS de la conversation. Citer @jardin-foret dans un ping prévient
  # ceux de ses membres qui y sont déjà — ça n'y fait entrer personne. L'inverse
  # ferait d'une citation une invitation, et fuiterait l'existence du ping.

  test "#798 — @groupe cite les membres du groupe QUI PARTICIPENT au ping" do
    outside = User.create!(email_address: "dehors-ping798@terranova.test", full_name: "Dora Dehors",
                          kind: "human", password: "password")
    Membership.find_or_create_by!(user: outside, hub: @hub) { |m| m.role = "member" }

    group = Group.create!(hub: @hub, name: "Jardin-forêt")
    [ @two, outside ].each { |u| group.group_memberships.create!(user: u) }

    message = post_message("@jardin-foret on avance ?")
    assert_equal [ @two ], message.mentions.map(&:mentioned_user),
      "seul le participant est cité — le ping ne s'ouvre pas au reste du groupe"
  end

  test "#798 — citée personnellement ET via son groupe : une seule mention" do
    group = Group.create!(hub: @hub, name: "Jardin-forêt")
    group.group_memberships.create!(user: @two)

    message = post_message("@Marie Dupont et le @jardin-foret : on avance ?")
    assert_equal 1, message.mentions.count
    assert_equal [ @two ], message.mentions.map(&:mentioned_user)
  end

  test "#798 — un groupe d'un autre hub ne se résout pas dans un ping" do
    intruder = Group.create!(hub: hubs(:catalunya), name: "Jardin-forêt")
    intruder.group_memberships.create!(user: @two)

    assert_empty post_message("@jardin-foret vous êtes là ?").mentions
  end

  test "#798 — l'auteur ne se cite pas en citant son propre groupe" do
    group = Group.create!(hub: @hub, name: "Jardin-forêt")
    [ @one, @two ].each { |u| group.group_memberships.create!(user: u) }

    message = post_message("@jardin-foret coucou")
    assert_equal [ @two ], message.mentions.map(&:mentioned_user)
  end
end
