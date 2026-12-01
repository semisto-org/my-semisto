require "test_helper"

# Déplacer / copier entre projets (Basecamp art. 1133, ISC-160/172).
#
# L'ancienne version rangeait TOUT sous le message board du projet cible et
# fabriquait un `Message` quel que soit le type source. Le geste n'étant offert
# que sur les messages, le défaut dormait : il se serait réveillé au premier
# écran qui l'aurait proposé — c'est-à-dire en étendant le ••• de la spine, ce
# qu'on est en train de faire.
class RecordingMoveCopyTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @a = Project.create!(hub: @hub, name: "Projet A", kind: "circle", creator: @user)
    @b = Project.create!(hub: @hub, name: "Projet B", kind: "circle", creator: @user)
    [ @a, @b ].each { |p| p.project_memberships.create!(user: @user) }
    @vault_a = @a.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @board_a = @a.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  def document(title: "La charte")
    rec = Recording.compose!(bucket: @a, creator: @user, parent: @vault_a,
                             recordable: Document.new, title: title)
    rec.recordable.update!(body: "<div>texte</div>")
    rec
  end

  test "un document déplacé atterrit dans le COFFRE du projet cible" do
    doc = document

    patch move_recording_path(doc), params: { target_project_id: @b.id }

    doc.reload
    assert_equal @b, doc.bucket
    assert_equal "Vault", doc.parent.recordable_type,
      "il atterrissait sous le message board : le document disparaissait de Docs et fichiers"
    assert_redirected_to document_path(doc), "et on repartait vers une page de message"
  end

  test "un message déplacé atterrit toujours sous le message board" do
    msg = Recording.compose!(bucket: @a, creator: @user, parent: @board_a,
                             recordable: Message.new(category: "Annonce"), title: "Bonjour")
    msg.recordable.update!(body: "<div>salut</div>")

    patch move_recording_path(msg), params: { target_project_id: @b.id }

    msg.reload
    assert_equal "MessageBoard", msg.parent.recordable_type
    assert_redirected_to message_path(msg)
  end

  test "l'outil d'accueil est installé s'il manque dans le projet cible" do
    doc = document
    assert_nil @b.tools.find_by(kind: "vault"), "le projet cible n'a pas encore de coffre"

    patch move_recording_path(doc), params: { target_project_id: @b.id }

    assert @b.tools.reload.find_by(kind: "vault"), "déplacer doit pouvoir créer l'outil d'accueil"
  end

  test "un document copié reste un document" do
    doc = document(title: "La charte")

    assert_difference -> { Recording.where(recordable_type: "Document").count }, 1 do
      patch copy_recording_path(doc), params: { target_project_id: @b.id }
    end

    copie = Recording.where(recordable_type: "Document", bucket_id: @b.id).last
    assert_equal "La charte", copie.title
    assert_equal "Vault", copie.parent.recordable_type
    assert_match "texte", copie.recordable.body.to_s
    # L'original ne bouge pas : copier n'est pas déplacer.
    assert_equal @a, doc.reload.bucket
  end

  test "copier refuse ce dont la copie n'a pas de sens évident" do
    sched = @a.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    event = Recording.compose!(bucket: @a, creator: @user, parent: sched,
                               recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 8, 3, 9)),
                               title: "Chantier")

    assert_no_difference -> { Recording.count } do
      patch copy_recording_path(event), params: { target_project_id: @b.id }
    end
    assert_response :unprocessable_entity,
      "mieux vaut refuser que fabriquer un objet du mauvais type"
  end

  # #686 (décision 2026-08-18) a renversé la prémisse pour la CARTE : elle se
  # déplace désormais, avec un atterrissage prévisible (le Triage du tableau
  # cible — voir card_move_copy_test). L'anti reste vrai pour ce qui vit encore
  # plus profond sans destination évidente : un commentaire.
  test "on ne déplace toujours pas un commentaire — ce qui vit plus profond sans destination évidente" do
    board = @a.tools.find_by(kind: "message_board").root_recording
    message = Recording.compose!(bucket: @a, creator: @user, parent: board,
                                 recordable: Message.new, title: "Porteur")
    commentaire = message.comment!(creator: @user, body: "<div>au fil</div>")

    patch move_recording_path(commentaire), params: { target_project_id: @b.id }

    assert_response :unprocessable_entity,
      "un commentaire appartient à son fil : « déplacer vers un projet » mentirait"
    assert_equal @a, commentaire.reload.bucket
  end
end
