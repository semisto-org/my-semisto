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
    @auteur = users(:one)
    @citee = users(:two)
    @dehors = User.create!(email_address: "dehors-camp@terranova.test", full_name: "Dora Dehors",
                           kind: "human", password: "password")
    @hub = hubs(:wallonie)
    # Les fixtures n'ont pas de display name — le scan matche des NOMS.
    @auteur.update!(full_name: "Michael Brasseur") if @auteur.composed_name.blank?
    @citee.update!(full_name: "Maïlys Vanloo") if @citee.composed_name.blank?
    sign_in_as @auteur
    post switch_hub_path(@hub)
    Membership.find_or_create_by!(user: @dehors, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @auteur)
    [ @auteur, @citee ].each { |u| @project.project_memberships.create!(user: u) }
    @campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @auteur).root_recording.recordable
  end

  def poste(body, creator: @auteur)
    @campfire.lines.create!(creator: creator, body: body)
  end

  def notifs(user, kind) = Notification.where(recipient: user, kind: kind)

  test "une @mention crée la mention et notifie IMMÉDIATEMENT — kind mention, jamais l'auteur" do
    assert_difference -> { notifs(@citee, "mention").count }, 1 do
      ligne = poste("@#{@citee.composed_name} tu peux regarder le four ?")
      assert_equal [ @citee.id ], ligne.mentions.pluck(:mentioned_user_id)
    end
    notification = notifs(@citee, "mention").last
    assert_equal @auteur, notification.actor
    assert_nil notification.coalesced_until_pass if notification.respond_to?(:coalesced_until_pass)
    assert_empty notifs(@auteur, "mention"), "s'auto-citer ne se notifie pas"
  end

  test "l'extraction est bornée aux membres du PROJET — citer quelqu'un du dehors ne crée rien" do
    ligne = poste("@#{@dehors.composed_name} viens voir")
    assert_empty ligne.mentions
    assert_empty notifs(@dehors, "mention")
  end

  test "le prénom suffit, et « @Marie » ne matche pas « @Mariette »" do
    prenom = @citee.composed_name.split.first
    ligne = poste("@#{prenom} dispo ?")
    assert_equal [ @citee.id ], ligne.mentions.pluck(:mentioned_user_id)

    mariette = User.create!(email_address: "mariette@terranova.test", full_name: "#{prenom}tte Longuet",
                            kind: "human", password: "password")
    @project.project_memberships.create!(user: mariette)
    ligne2 = poste("@#{prenom} seulement")
    assert_not_includes ligne2.mentions.pluck(:mentioned_user_id), mariette.id
  end

  test "le mentionné sort du batch « chat » coalescé de la même ligne — une seule voix, la dirigée" do
    @campfire.recording.subscribe!(@citee)
    assert_difference -> { notifs(@citee, "mention").count }, 1 do
      assert_no_difference -> { notifs(@citee, "chat").count } do
        poste("@#{@citee.composed_name} regarde ça")
      end
    end
    # Un abonné NON cité garde le canal ambiant.
    assert_difference -> { notifs(@citee, "chat").count }, 1 do
      poste("rien de dirigé ici")
    end
  end

  test "le moteur calme s'applique : silence total = la mention attend (#794)" do
    @citee.silence_notifications!
    # #794 — être cité pendant « Chut… » n'efface pas la citation : on la retrouve
    # à la levée. C'est exactement le cas que l'ancien comportement perdait.
    assert_difference -> { notifs(@citee, "mention").count }, 1 do
      poste("@#{@citee.composed_name} tu dors ?")
    end
  end

  test "l'édition resynchronise — retirer la citation retire la mention" do
    ligne = poste("@#{@citee.composed_name} premier jet")
    assert_equal 1, ligne.mentions.count
    ligne.update!(body: "plus personne de cité")
    assert_empty ligne.mentions.reload
  end

  test "une ligne RICHE est scannée sur son texte plat" do
    ligne = @campfire.lines.create!(creator: @auteur, rich_body: "<div>Vu avec @#{@citee.composed_name} ce matin</div>")
    assert_equal [ @citee.id ], ligne.mentions.reload.pluck(:mentioned_user_id)
  end

  test "le salon rend la mention SURLIGNÉE — depuis les mentions enregistrées, corps échappé d'abord" do
    poste("@#{@citee.composed_name} <script>alert(1)</script>")
    get messagerie_salon_path(@campfire.recording)
    assert_response :success
    assert_select ".text-brand-700", text: /@#{Regexp.escape(@citee.composed_name)}/
    assert_not_includes response.body, "<script>alert(1)</script>", "le corps reste échappé — on marque APRÈS l'échappement"
  end

  test "Nova @mentionnée garde son invocation — aucune régression du summon" do
    nova = User.find_by(kind: "ai") || User.create!(email_address: "nova@terranova.test", full_name: "Nova", kind: "ai", password: "password")
    @project.project_memberships.find_or_create_by!(user: nova)
    assert_nothing_raised do
      poste("@nova un résumé ?")
    end
    assert_empty notifs(nova, "mention"), "une IA ne reçoit pas de notification humaine"
  end
  # --- #798 : la @mention d'un GROUPE notifie le groupe ------------------------

  test "#798 — @groupe notifie les membres du groupe présents dans le salon" do
    groupe = Group.create!(hub: @hub, name: "Jardin-forêt")
    [ @citee, @dehors ].each { |u| groupe.group_memberships.create!(user: u) }

    # `@dehors` est dans le groupe mais PAS dans le projet du salon : il n'est
    # pas cité. Citer un groupe ne fait entrer personne — il prévient ceux de ses
    # membres qui pouvaient déjà voir la conversation.
    assert_difference -> { notifs(@citee, "mention").count }, 1 do
      ligne = poste("@jardin-foret on se retrouve à 14 h ?")
      assert_equal [ @citee.id ], ligne.mentions.pluck(:mentioned_user_id)
    end
    assert_equal 0, notifs(@dehors, "mention").count,
      "un membre du groupe hors du projet ne reçoit rien — le salon ne s'ouvre pas"
  end

  test "#798 — citée personnellement ET via son groupe : une seule notification" do
    groupe = Group.create!(hub: @hub, name: "Jardin-forêt")
    groupe.group_memberships.create!(user: @citee)

    assert_difference -> { notifs(@citee, "mention").count }, 1 do
      ligne = poste("@#{@citee.composed_name} et tout le @jardin-foret : rendez-vous à 14 h")
      assert_equal [ @citee.id ], ligne.mentions.pluck(:mentioned_user_id),
        "une personne citée deux fois reste UNE personne citée"
      assert_equal 1, ligne.mentions.count
    end
  end

  test "#798 — l'auteur ne se cite pas lui-même en citant son propre groupe" do
    groupe = Group.create!(hub: @hub, name: "Jardin-forêt")
    [ @auteur, @citee ].each { |u| groupe.group_memberships.create!(user: u) }

    ligne = poste("@jardin-foret coucou")
    assert_equal [ @citee.id ], ligne.mentions.pluck(:mentioned_user_id)
    assert_equal 0, notifs(@auteur, "mention").count
  end

  test "#798 — un groupe d'un AUTRE hub n'est pas résolu" do
    autre_hub = hubs(:catalunya)
    intrus = Group.create!(hub: autre_hub, name: "Jardin-forêt")
    intrus.group_memberships.create!(user: @citee)

    ligne = poste("@jardin-foret vous êtes là ?")
    assert_empty ligne.mentions, "l'isolation de hub vaut aussi pour les groupes cités"
  end

  test "#798 — retirer le @groupe du corps retire les mentions qu'il portait" do
    groupe = Group.create!(hub: @hub, name: "Jardin-forêt")
    groupe.group_memberships.create!(user: @citee)

    ligne = poste("@jardin-foret rendez-vous à 14 h")
    assert_equal 1, ligne.mentions.count

    ligne.update!(body: "finalement rendez-vous demain")
    assert_empty ligne.mentions.reload, "le corps est la source de vérité, groupes compris"
  end

  # Une citation qui notifie doit SE VOIR : le corps porte « @jardin-foret », et
  # aucun nom de personne ne matche ce handle. Sans le surlignage de groupe, on
  # prévenait tout un cercle en affichant du texte ordinaire.
  test "#798 — le @groupe cité est surligné comme une citation de personne" do
    groupe = Group.create!(hub: @hub, name: "Jardin-forêt")
    groupe.group_memberships.create!(user: @citee)
    poste("@jardin-foret rendez-vous à 14 h")

    get messagerie_salon_path(@campfire.recording)
    assert_response :success
    assert_select "span.text-brand-700", text: "@jardin-foret"
  end

  # Et un groupe sans destinataire dans le salon n'est PAS surligné : il n'a rien
  # notifié, le surligner promettrait une audience qui n'existe pas.
  test "#798 — un groupe sans membre dans le salon n'est pas surligné" do
    Group.create!(hub: @hub, name: "Cercle Absent")
    poste("@cercle-absent quelqu'un ?")

    get messagerie_salon_path(@campfire.recording)
    assert_response :success
    assert_select "span.text-brand-700", text: "@cercle-absent", count: 0
  end
end
