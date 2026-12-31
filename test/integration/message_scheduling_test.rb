require "test_helper"

# #787 — programmer la publication d'un MESSAGE. La mécanique n'existait que pour
# les documents ; pire, le job DÉSARMAIT tout brouillon non-document et
# `Draft#publish!` levait hors document — un message programmé n'aurait jamais
# été publié, en silence. `Draft::KINDS` contenait pourtant « message » depuis
# le début : ce qui manquait était une DESTINATION enregistrée.
class MessageSchedulingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # Le composeur offre une date et un bouton « Programmer la publication » : l'écran de rédaction est
  # celui de l'app React (#293), et ce que le serveur en fait se prouve ici, dans les tests suivants et
  # dans `api_my_project_message_write_test` ; l'écran lui-même, dans `MessageEcrire.test.tsx` (programmer :
  # la date est exigée, une date passée se dit sur le champ).

  test "programmer crée un brouillon daté qui retient son tableau, sans publier" do
    assert_no_difference -> { Message.count } do
      assert_difference -> { Draft.count }, 1 do
        post message_board_messages_path(@board),
             params: { message: { title: "Rentrée", body: "<div>On reprend</div>" },
                       commit_action: "schedule", publish_at: "2026-09-01T09:00", notify: "none" }
      end
    end

    draft = Draft.order(:id).last
    assert draft.scheduled?
    assert_equal "message", draft.kind
    assert_equal "Rentrée", draft.title
    assert_equal @board, draft.message_board_recording
    assert_equal @board, draft.destination
  end

  # Le piège maison : le conteneur de prod tourne en UTC. Une heure saisie
  # « 09:00 » doit être 9 h à Bruxelles, pas 9 h UTC.
  test "l'heure programmée est celle du hub, pas celle du serveur" do
    post message_board_messages_path(@board),
         params: { message: { title: "Rentrée", body: "<div>x</div>" },
                   commit_action: "schedule", publish_at: "2026-09-01T09:00" }
    draft = Draft.order(:id).last
    assert_equal 9, draft.publish_at.in_time_zone(@hub.timezone).hour
  end

  test "programmer sans date le refuse plutôt que de publier tout de suite" do
    assert_no_difference -> { Draft.count } do
      post message_board_messages_path(@board),
           params: { message: { title: "Rentrée", body: "<div>x</div>" }, commit_action: "schedule" }
    end
    assert_redirected_to new_message_board_message_path(@board)
    assert_equal I18n.t("flash.messages.schedule_needs_date"), flash[:alert]
  end

  test "publier normalement n'est pas touché" do
    assert_difference -> { Message.count }, 1 do
      post message_board_messages_path(@board),
           params: { message: { title: "Direct", body: "<div>maintenant</div>" }, notify: "none" }
    end
  end

  # --- Le job ----------------------------------------------------------------

  test "le job publie le message à l'échéance, sur le bon tableau" do
    post message_board_messages_path(@board),
         params: { message: { title: "Rentrée", body: "<div>On reprend</div>" },
                   commit_action: "schedule", publish_at: "2026-09-01T09:00", notify: "none" }
    draft = Draft.order(:id).last

    assert_difference -> { Draft.count }, -1 do
      assert_difference -> { Message.count }, 1 do
        ScheduledDraftPublishJob.new.perform(now: draft.publish_at + 1.minute)
      end
    end

    recording = Recording.where(recordable_type: "Message").order(:id).last
    assert_equal @board, recording.parent
    assert_equal @project, recording.bucket
    assert_equal "active", recording.status
    assert_equal "Rentrée", recording.title
    assert_equal @user, recording.creator
    assert_includes recording.recordable.body.to_s, "On reprend"
    assert recording.subscribed?(@user), "l'auteur suit son propre message"
  end

  test "le job ne touche pas un brouillon dont l'heure n'est pas venue" do
    post message_board_messages_path(@board),
         params: { message: { title: "Plus tard", body: "<div>x</div>" },
                   commit_action: "schedule", publish_at: "2026-09-01T09:00" }
    draft = Draft.order(:id).last

    assert_no_difference -> { Message.count } do
      ScheduledDraftPublishJob.new.perform(now: draft.publish_at - 1.hour)
    end
    assert Draft.exists?(draft.id)
  end

  # La publication différée doit prévenir comme la publication manuelle : un
  # message qui part seul et que personne ne voit ne sert à rien.
  test "le message publié par le job prévient, selon le mode figé à la programmation" do
    @project.project_memberships.find_or_create_by!(user: @other_one)
    post message_board_messages_path(@board),
         params: { message: { title: "Rentrée", body: "<div>x</div>" },
                   commit_action: "schedule", publish_at: "2026-09-01T09:00",
                   notify: "selected", notify_user_ids: [ @other_one.id ] }
    draft = Draft.order(:id).last

    assert_difference -> { Notification.where(recipient: @other_one).count }, 1 do
      ScheduledDraftPublishJob.new.perform(now: draft.publish_at + 1.minute)
    end
    notif = Notification.where(recipient: @other_one).order(:id).last
    assert_equal "message", notif.kind
    assert_equal @user, notif.actor
  end

  test "en mode « personne », le job ne prévient personne" do
    @project.project_memberships.find_or_create_by!(user: @other_one)
    post message_board_messages_path(@board),
         params: { message: { title: "Discret", body: "<div>x</div>" },
                   commit_action: "schedule", publish_at: "2026-09-01T09:00", notify: "none" }
    draft = Draft.order(:id).last

    assert_no_difference -> { Notification.where(recipient: @other_one).count } do
      ScheduledDraftPublishJob.new.perform(now: draft.publish_at + 1.minute)
    end
  end

  # ISC-47 — l'accès se vérifie AU MOMENT de la publication : un auteur retiré du
  # projet entre-temps ne publie pas en son nom dans un projet devenu fermé. Le
  # brouillon est DÉSARMÉ, pas détruit — le contenu appartient à son auteur.
  test "un auteur qui a perdu l'accès ne publie pas : le brouillon est désarmé" do
    @project.update!(access: "invite_only")
    post message_board_messages_path(@board),
         params: { message: { title: "Rentrée", body: "<div>x</div>" },
                   commit_action: "schedule", publish_at: "2026-09-01T09:00" }
    draft = Draft.order(:id).last
    # On le sort du projet ET de l'administration du hub, sinon il voit tout.
    @project.project_memberships.where(user: @user).destroy_all
    @hub.memberships.find_by(user: @user).update_column(:role, "member")

    assert_no_difference -> { Message.count } do
      ScheduledDraftPublishJob.new.perform(now: draft.publish_at + 1.minute)
    end
    draft.reload
    assert_nil draft.publish_at, "le brouillon est désarmé"
    assert Draft.exists?(draft.id), "et surtout PAS détruit : le contenu est à son auteur"
  end

  # Un brouillon sans destination (l'ancien cas, saisi depuis l'écran Brouillons)
  # ne peut pas être publié seul : il est désarmé, pas perdu.
  test "un brouillon sans destination est désarmé, pas publié" do
    draft = @user.drafts.create!(hub: @hub, kind: "message", title: "Orphelin",
                                 body: "<div>x</div>", publish_at: 1.hour.ago)
    assert_no_difference -> { Message.count } do
      ScheduledDraftPublishJob.new.perform
    end
    assert_nil draft.reload.publish_at
  end

  # « Enregistrer le brouillon » depuis le composeur retient lui aussi le
  # tableau : sans destination, ce brouillon-là n'aurait jamais pu être programmé.
  test "un brouillon simple enregistré depuis un tableau retient ce tableau" do
    post drafts_path(message_board_id: @board.id),
         params: { message: { title: "À finir", body: "<div>x</div>" } }
    draft = Draft.order(:id).last
    assert_equal @board, draft.message_board_recording
  end

  test "un message_board_id d'un autre hub n'entre pas dans le brouillon" do
    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Fora", kind: "circle", creator: @user)
    other_board = other_project.install_tool!(kind: "message_board", name: "Avisos", creator: @user).root_recording

    post drafts_path(message_board_id: other_board.id),
         params: { message: { title: "Fuite ?", body: "<div>x</div>" } }
    assert_nil Draft.order(:id).last.message_board_recording
  end

  # Le document ne doit rien perdre au passage : `publish!` sert les deux genres.
  test "la publication programmée d'un document marche toujours" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    post vault_documents_path(vault),
         params: { document: { title: "Charte", body: "<div>Les règles</div>" },
                   commit_action: "schedule", publish_at: "2026-09-01T09:00", notify: "none" }
    draft = Draft.order(:id).last

    assert_difference -> { Document.count }, 1 do
      ScheduledDraftPublishJob.new.perform(now: draft.publish_at + 1.minute)
    end
    assert_equal vault, Recording.where(recordable_type: "Document").order(:id).last.parent
  end
end
