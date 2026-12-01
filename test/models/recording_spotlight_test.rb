require "test_helper"

# #1062 (ISC-960/964) — LES RÈGLES DE LA MISE EN AVANT, LÀ OÙ ELLES VIVENT.
#
# Ce banc-ci ne passe par aucun contrôleur : c'est le point. Le geste a deux
# portes (l'écran et l'API) plus un `PATCH` forgé, et une garde qui ne tiendrait
# que dans l'une des trois n'est pas une garde. Tout ce qui est vérifié ici l'est
# donc en écrivant directement le modèle — le chemin qu'aucune vue ne protège.
class RecordingSpotlightTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @membre = users(:two)          # membre du hub, PAS admin
    @admin = users(:one)           # admin du hub

    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin)
    @project.project_memberships.create!(user: @membre)
    @board = Recording.compose!(bucket: @project, creator: @membre, recordable: MessageBoard.new, title: "Annonces")
  end

  def un_message(titre = "Point météo")
    Recording.compose!(bucket: @project, creator: @membre, parent: @board, recordable: Message.new, title: titre)
  end

  # ── L'état, l'ordre, l'auteur ───────────────────────────────────────────────

  test "hisser pose l'horodatage, l'auteur, et laisse une trace au journal" do
    recording = un_message
    assert_not recording.spotlighted?

    assert_difference -> { Event.where(target: recording, action: "spotlighted").count }, 1 do
      recording.spotlight!(by: @membre)
    end

    assert recording.reload.spotlighted?
    assert_equal @membre.id, recording.spotlighted_by_id
  end

  test "retirer efface l'état et laisse sa propre trace" do
    recording = un_message
    recording.spotlight!(by: @membre)

    assert_difference -> { Event.where(target: recording, action: "unspotlighted").count }, 1 do
      recording.unspotlight!(by: @membre)
    end
    assert_not recording.reload.spotlighted?
    assert_nil recording.spotlighted_by_id
  end

  test "le scope rend les mis en avant du plus ANCIENNEMENT hissé au plus récent" do
    premier = un_message("Premier")
    second = un_message("Second")
    troisieme = un_message("Troisième")

    # Hissés dans le désordre, avec des horodatages distincts : c'est l'ancienneté
    # de la MISE EN AVANT qui ordonne, pas celle de l'élément.
    second.update!(spotlighted_at: 3.hours.ago, spotlighted_by: @membre)
    troisieme.update!(spotlighted_at: 2.hours.ago, spotlighted_by: @membre)
    premier.update!(spotlighted_at: 1.hour.ago, spotlighted_by: @membre)

    assert_equal [ second.id, troisieme.id, premier.id ],
                 @project.recordings.spotlighted.pluck(:id)
  end

  # ── Le plafond, AU MODÈLE ───────────────────────────────────────────────────

  test "la onzième mise en avant d'un projet est refusée" do
    Recording::SPOTLIGHT_CAP.times { |i| un_message("M#{i}").spotlight!(by: @membre) }
    assert_equal Recording::SPOTLIGHT_CAP, @project.recordings.spotlighted.count

    onzieme = un_message("Onzième")
    assert_raises(ActiveRecord::RecordInvalid) { onzieme.spotlight!(by: @membre) }
    assert_not onzieme.reload.spotlighted?
  end

  test "le plafond se compte PAR PROJET, pas par hub" do
    Recording::SPOTLIGHT_CAP.times { |i| un_message("M#{i}").spotlight!(by: @membre) }

    voisin = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @admin)
    voisin.project_memberships.create!(user: @membre)
    board = Recording.compose!(bucket: voisin, creator: @membre, recordable: MessageBoard.new, title: "Annonces")
    ailleurs = Recording.compose!(bucket: voisin, creator: @membre, parent: board,
                                  recordable: Message.new, title: "Chez le voisin")

    ailleurs.spotlight!(by: @membre)
    assert ailleurs.reload.spotlighted?
  end

  test "retirer une mise en avant rouvre une place sous le plafond" do
    hisses = Array.new(Recording::SPOTLIGHT_CAP) { |i| un_message("M#{i}").tap { |r| r.spotlight!(by: @membre) } }
    hisses.first.unspotlight!(by: @membre)

    suivant = un_message("Le suivant")
    suivant.spotlight!(by: @membre)
    assert suivant.reload.spotlighted?
  end

  # ── Le lien ne peut pas mentir ──────────────────────────────────────────────

  test "un type sans page à lui ne se met pas en avant" do
    commentaire = @board.comment!(creator: @membre, body: "<div>Bien reçu</div>")
    assert_not EverythingHelper::DEEP_LINKED_TYPES.key?("Comment"),
               "prémisse du test : Comment est déclaré NON lié en profondeur"

    assert_raises(ActiveRecord::RecordInvalid) { commentaire.spotlight!(by: @membre) }
    assert_not commentaire.reload.spotlighted?
  end

  # ── Qui a le droit ──────────────────────────────────────────────────────────

  test "une personne hors du projet ne met rien en avant, même par un update direct" do
    hors = User.create!(email_address: "hors@example.com", password: "password-secrete")
    Membership.create!(user: hors, hub: @hub, role: "member")
    recording = un_message

    assert_not recording.spotlightable_by?(hors)
    assert_raises(ActiveRecord::RecordInvalid) do
      recording.update!(spotlighted_at: Time.current, spotlighted_by: hors)
    end
  end

  test "une mise en avant sans auteur est refusée" do
    recording = un_message
    assert_raises(ActiveRecord::RecordInvalid) { recording.update!(spotlighted_at: Time.current) }
  end

  test "un admin du hub met en avant sans être membre du projet" do
    recording = un_message
    assert_not @project.member_ids.include?(@admin.id), "prémisse : l'admin n'est pas membre du projet"
    assert recording.spotlightable_by?(@admin)
    recording.spotlight!(by: @admin)
    assert recording.reload.spotlighted?
  end

  # ── Fin de vie : la mise en avant part avec l'élément ───────────────────────

  test "archiver retire la mise en avant" do
    recording = un_message
    recording.spotlight!(by: @membre)
    recording.archive_with_children!
    assert_not recording.reload.spotlighted?
  end

  test "jeter retire la mise en avant" do
    recording = un_message
    recording.spotlight!(by: @membre)
    recording.trash!
    assert_not recording.reload.spotlighted?
  end

  test "un ENFANT emporté par l'archivage de son parent perd aussi sa mise en avant" do
    todoset = Recording.compose!(bucket: @project, creator: @membre, recordable: Todoset.new, title: "Tâches")
    liste = Recording.compose!(bucket: @project, creator: @membre, parent: todoset,
                               recordable: Todolist.new, title: "Semis")
    liste.spotlight!(by: @membre)

    todoset.archive_with_children!
    assert_not liste.reload.spotlighted?, "l'enfant part par un update! direct — la garde doit être sur le save"
  end

  test "restaurer NE remet PAS en avant : c'est un geste volontaire" do
    recording = un_message
    recording.spotlight!(by: @membre)
    recording.archive_with_children!
    recording.restore_with_children!

    assert_equal "active", recording.reload.status
    assert_not recording.spotlighted?
  end

  test "un élément archivé ne peut pas être mis en avant" do
    recording = un_message
    recording.archive_with_children!
    assert_not recording.spotlightable_by?(@membre)
    assert_raises(ActiveRecord::RecordInvalid) { recording.spotlight!(by: @membre) }
  end

  # ── Le silence ──────────────────────────────────────────────────────────────

  test "mettre en avant n'interpelle personne : aucun mail, aucune notification" do
    recording = un_message
    @project.project_memberships.create!(user: @admin)
    recording.subscriptions.create!(user: @admin)

    assert_no_difference [ -> { Notification.count }, -> { ActionMailer::Base.deliveries.size } ] do
      assert_no_enqueued_emails do
        recording.spotlight!(by: @membre)
        recording.unspotlight!(by: @membre)
      end
    end
  end
end
