require "test_helper"

# @mention Campfire (loop autonome it. 5) — le vrai reste de SEQUENCING 1.5 :
# être cité dans un salon doit prévenir IMMÉDIATEMENT (kind « mention »,
# dirigé), là où l'ambiant reste le « chat » coalescé 30 min d'ISC-467. Sans
# ça, citer quelqu'un qui ne suit pas le salon ne prévient PERSONNE, et citer
# un abonné le prévient... une demi-heure plus tard, noyé dans le batch.
#
# L'extraction est le MÊME scan que les pings (concern MentionScan — un seul
# vocabulaire de @mention dans l'app), bornée aux MEMBRES DU PROJET du salon :
# citer quelqu'un du dehors n'a pas de destinataire et fuiterait l'existence
# de la conversation.
class CampfireMentionsTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:one)
    @quoted = users(:two)
    @outside = User.create!(email_address: "dehors-camp@terranova.test", full_name: "Dora Dehors",
                           kind: "human", password: "password")
    @hub = hubs(:wallonie)
    # Les fixtures n'ont pas de display name — le scan matche des NOMS.
    @author.update!(full_name: "Michael Brasseur") if @author.composed_name.blank?
    @quoted.update!(full_name: "Maïlys Vanloo") if @quoted.composed_name.blank?
    sign_in_as @author
    post switch_hub_path(@hub)
    Membership.find_or_create_by!(user: @outside, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
    [ @author, @quoted ].each { |u| @project.project_memberships.create!(user: u) }
    @campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @author).root_recording.recordable
  end

  def position(body, creator: @author)
    @campfire.lines.create!(creator: creator, body: body)
  end

  def notifs(user, kind) = Notification.where(recipient: user, kind: kind)

  test "une @mention crée la mention et notifie IMMÉDIATEMENT — kind mention, jamais l'auteur" do
    assert_difference -> { notifs(@quoted, "mention").count }, 1 do
      row = position("@#{@quoted.composed_name} tu peux regarder le four ?")
      assert_equal [ @quoted.id ], row.mentions.pluck(:mentioned_user_id)
    end
    notification = notifs(@quoted, "mention").last
    assert_equal @author, notification.actor
    assert_nil notification.coalesced_until_pass if notification.respond_to?(:coalesced_until_pass)
    assert_empty notifs(@author, "mention"), "s'auto-citer ne se notifie pas"
  end

  test "l'extraction est bornée aux membres du PROJET — citer quelqu'un du dehors ne crée rien" do
    row = position("@#{@outside.composed_name} viens voir")
    assert_empty row.mentions
    assert_empty notifs(@outside, "mention")
  end

  test "le prénom suffit, et « @Marie » ne matche pas « @Mariette »" do
    first_name = @quoted.composed_name.split.first
    row = position("@#{first_name} dispo ?")
    assert_equal [ @quoted.id ], row.mentions.pluck(:mentioned_user_id)

    mariette = User.create!(email_address: "mariette@terranova.test", full_name: "#{first_name}tte Longuet",
                            kind: "human", password: "password")
    @project.project_memberships.create!(user: mariette)
    row2 = position("@#{first_name} seulement")
    assert_not_includes row2.mentions.pluck(:mentioned_user_id), mariette.id
  end

  test "le mentionné sort du batch « chat » coalescé de la même ligne — une seule voix, la dirigée" do
    @campfire.recording.subscribe!(@quoted)
    assert_difference -> { notifs(@quoted, "mention").count }, 1 do
      assert_no_difference -> { notifs(@quoted, "chat").count } do
        position("@#{@quoted.composed_name} regarde ça")
      end
    end
    # Un abonné NON cité garde le canal ambiant.
    assert_difference -> { notifs(@quoted, "chat").count }, 1 do
      position("rien de dirigé ici")
    end
  end

  test "le moteur calme s'applique : silence total = la mention attend (#794)" do
    @quoted.silence_notifications!
    # #794 — être cité pendant « Chut… » n'efface pas la citation : on la retrouve
    # à la levée. C'est exactement le cas que l'ancien comportement perdait.
    assert_difference -> { notifs(@quoted, "mention").count }, 1 do
      position("@#{@quoted.composed_name} tu dors ?")
    end
  end

  test "l'édition resynchronise — retirer la citation retire la mention" do
    row = position("@#{@quoted.composed_name} premier jet")
    assert_equal 1, row.mentions.count
    row.update!(body: "plus personne de cité")
    assert_empty row.mentions.reload
  end

  test "une ligne RICHE est scannée sur son texte plat" do
    row = @campfire.lines.create!(creator: @author, rich_body: "<div>Vu avec @#{@quoted.composed_name} ce matin</div>")
    assert_equal [ @quoted.id ], row.mentions.reload.pluck(:mentioned_user_id)
  end

  test "Nova @mentionnée garde son invocation — aucune régression du summon" do
    nova = User.find_by(kind: "ai") || User.create!(email_address: "nova@terranova.test", full_name: "Nova", kind: "ai", password: "password")
    @project.project_memberships.find_or_create_by!(user: nova)
    assert_nothing_raised do
      position("@nova un résumé ?")
    end
    assert_empty notifs(nova, "mention"), "une IA ne reçoit pas de notification humaine"
  end
  # --- #798 : la @mention d'un GROUPE notifie le groupe ------------------------

  test "#798 — @groupe notifie les membres du groupe présents dans le salon" do
    group = Group.create!(hub: @hub, name: "Jardin-forêt")
    [ @quoted, @outside ].each { |u| group.group_memberships.create!(user: u) }

    # `@dehors` est dans le groupe mais PAS dans le projet du salon : il n'est
    # pas cité. Citer un groupe ne fait entrer personne — il prévient ceux de ses
    # membres qui pouvaient déjà voir la conversation.
    assert_difference -> { notifs(@quoted, "mention").count }, 1 do
      row = position("@jardin-foret on se retrouve à 14 h ?")
      assert_equal [ @quoted.id ], row.mentions.pluck(:mentioned_user_id)
    end
    assert_equal 0, notifs(@outside, "mention").count,
      "un membre du groupe hors du projet ne reçoit rien — le salon ne s'ouvre pas"
  end

  test "#798 — citée personnellement ET via son groupe : une seule notification" do
    group = Group.create!(hub: @hub, name: "Jardin-forêt")
    group.group_memberships.create!(user: @quoted)

    assert_difference -> { notifs(@quoted, "mention").count }, 1 do
      row = position("@#{@quoted.composed_name} et tout le @jardin-foret : rendez-vous à 14 h")
      assert_equal [ @quoted.id ], row.mentions.pluck(:mentioned_user_id),
        "une personne citée deux fois reste UNE personne citée"
      assert_equal 1, row.mentions.count
    end
  end

  test "#798 — l'auteur ne se cite pas lui-même en citant son propre groupe" do
    group = Group.create!(hub: @hub, name: "Jardin-forêt")
    [ @author, @quoted ].each { |u| group.group_memberships.create!(user: u) }

    row = position("@jardin-foret coucou")
    assert_equal [ @quoted.id ], row.mentions.pluck(:mentioned_user_id)
    assert_equal 0, notifs(@author, "mention").count
  end

  test "#798 — un groupe d'un AUTRE hub n'est pas résolu" do
    other_hub = hubs(:catalunya)
    intruder = Group.create!(hub: other_hub, name: "Jardin-forêt")
    intruder.group_memberships.create!(user: @quoted)

    row = position("@jardin-foret vous êtes là ?")
    assert_empty row.mentions, "l'isolation de hub vaut aussi pour les groupes cités"
  end

  test "#798 — retirer le @groupe du corps retire les mentions qu'il portait" do
    group = Group.create!(hub: @hub, name: "Jardin-forêt")
    group.group_memberships.create!(user: @quoted)

    row = position("@jardin-foret rendez-vous à 14 h")
    assert_equal 1, row.mentions.count

    row.update!(body: "finalement rendez-vous demain")
    assert_empty row.mentions.reload, "le corps est la source de vérité, groupes compris"
  end
end
