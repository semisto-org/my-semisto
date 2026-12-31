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
    @member = users(:two)          # membre du hub, PAS admin
    @admin = users(:one)           # admin du hub

    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin)
    @project.project_memberships.create!(user: @member)
    @board = Recording.compose!(bucket: @project, creator: @member, recordable: MessageBoard.new, title: "Annonces")
  end

  def a_message(title = "Point météo")
    Recording.compose!(bucket: @project, creator: @member, parent: @board, recordable: Message.new, title: title)
  end

  # ── L'état, l'ordre, l'auteur ───────────────────────────────────────────────

  test "hisser pose l'horodatage, l'auteur, et laisse une trace au journal" do
    recording = a_message
    assert_not recording.spotlighted?

    assert_difference -> { Event.where(target: recording, action: "spotlighted").count }, 1 do
      recording.spotlight!(by: @member)
    end

    assert recording.reload.spotlighted?
    assert_equal @member.id, recording.spotlighted_by_id
  end

  test "retirer efface l'état et laisse sa propre trace" do
    recording = a_message
    recording.spotlight!(by: @member)

    assert_difference -> { Event.where(target: recording, action: "unspotlighted").count }, 1 do
      recording.unspotlight!(by: @member)
    end
    assert_not recording.reload.spotlighted?
    assert_nil recording.spotlighted_by_id
  end

  test "le scope rend les mis en avant du plus ANCIENNEMENT hissé au plus récent" do
    first = a_message("Premier")
    second = a_message("Second")
    third = a_message("Troisième")

    # Hissés dans le désordre, avec des horodatages distincts : c'est l'ancienneté
    # de la MISE EN AVANT qui ordonne, pas celle de l'élément.
    second.update!(spotlighted_at: 3.hours.ago, spotlighted_by: @member)
    third.update!(spotlighted_at: 2.hours.ago, spotlighted_by: @member)
    first.update!(spotlighted_at: 1.hour.ago, spotlighted_by: @member)

    assert_equal [ second.id, third.id, first.id ],
                 @project.recordings.spotlighted.pluck(:id)
  end

  # ── Le plafond, AU MODÈLE ───────────────────────────────────────────────────

  test "la onzième mise en avant d'un projet est refusée" do
    Recording::SPOTLIGHT_CAP.times { |i| a_message("M#{i}").spotlight!(by: @member) }
    assert_equal Recording::SPOTLIGHT_CAP, @project.recordings.spotlighted.count

    eleventh = a_message("Onzième")
    assert_raises(ActiveRecord::RecordInvalid) { eleventh.spotlight!(by: @member) }
    assert_not eleventh.reload.spotlighted?
  end

  test "le plafond se compte PAR PROJET, pas par hub" do
    Recording::SPOTLIGHT_CAP.times { |i| a_message("M#{i}").spotlight!(by: @member) }

    neighbour = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @admin)
    neighbour.project_memberships.create!(user: @member)
    board = Recording.compose!(bucket: neighbour, creator: @member, recordable: MessageBoard.new, title: "Annonces")
    elsewhere = Recording.compose!(bucket: neighbour, creator: @member, parent: board,
                                  recordable: Message.new, title: "Chez le voisin")

    elsewhere.spotlight!(by: @member)
    assert elsewhere.reload.spotlighted?
  end

  test "retirer une mise en avant rouvre une place sous le plafond" do
    hisses = Array.new(Recording::SPOTLIGHT_CAP) { |i| a_message("M#{i}").tap { |r| r.spotlight!(by: @member) } }
    hisses.first.unspotlight!(by: @member)

    following = a_message("Le suivant")
    following.spotlight!(by: @member)
    assert following.reload.spotlighted?
  end

  # ── Le lien ne peut pas mentir ──────────────────────────────────────────────

  test "un type sans page à lui ne se met pas en avant" do
    comment = @board.comment!(creator: @member, body: "<div>Bien reçu</div>")
    assert_not EverythingHelper::DEEP_LINKED_TYPES.key?("Comment"),
               "prémisse du test : Comment est déclaré NON lié en profondeur"

    assert_raises(ActiveRecord::RecordInvalid) { comment.spotlight!(by: @member) }
    assert_not comment.reload.spotlighted?
  end

  # ── Qui a le droit ──────────────────────────────────────────────────────────

  test "une personne hors du projet ne met rien en avant, même par un update direct" do
    outside = User.create!(email_address: "hors@example.com", password: "password-secrete")
    Membership.create!(user: outside, hub: @hub, role: "member")
    recording = a_message

    assert_not recording.spotlightable_by?(outside)
    assert_raises(ActiveRecord::RecordInvalid) do
      recording.update!(spotlighted_at: Time.current, spotlighted_by: outside)
    end
  end

  test "une mise en avant sans auteur est refusée" do
    recording = a_message
    assert_raises(ActiveRecord::RecordInvalid) { recording.update!(spotlighted_at: Time.current) }
  end

  test "un admin du hub met en avant sans être membre du projet" do
    recording = a_message
    assert_not @project.member_ids.include?(@admin.id), "prémisse : l'admin n'est pas membre du projet"
    assert recording.spotlightable_by?(@admin)
    recording.spotlight!(by: @admin)
    assert recording.reload.spotlighted?
  end

  # ── Fin de vie : la mise en avant part avec l'élément ───────────────────────

  test "archiver retire la mise en avant" do
    recording = a_message
    recording.spotlight!(by: @member)
    recording.archive_with_children!
    assert_not recording.reload.spotlighted?
  end

  test "jeter retire la mise en avant" do
    recording = a_message
    recording.spotlight!(by: @member)
    recording.trash!
    assert_not recording.reload.spotlighted?
  end

  test "un ENFANT emporté par l'archivage de son parent perd aussi sa mise en avant" do
    todoset = Recording.compose!(bucket: @project, creator: @member, recordable: Todoset.new, title: "Tâches")
    list = Recording.compose!(bucket: @project, creator: @member, parent: todoset,
                               recordable: Todolist.new, title: "Semis")
    list.spotlight!(by: @member)

    todoset.archive_with_children!
    assert_not list.reload.spotlighted?, "l'enfant part par un update! direct — la garde doit être sur le save"
  end

  test "restaurer NE remet PAS en avant : c'est un geste volontaire" do
    recording = a_message
    recording.spotlight!(by: @member)
    recording.archive_with_children!
    recording.restore_with_children!

    assert_equal "active", recording.reload.status
    assert_not recording.spotlighted?
  end

  test "un élément archivé ne peut pas être mis en avant" do
    recording = a_message
    recording.archive_with_children!
    assert_not recording.spotlightable_by?(@member)
    assert_raises(ActiveRecord::RecordInvalid) { recording.spotlight!(by: @member) }
  end

  # ── Le silence ──────────────────────────────────────────────────────────────

  test "mettre en avant n'interpelle personne : aucun mail, aucune notification" do
    recording = a_message
    @project.project_memberships.create!(user: @admin)
    recording.subscriptions.create!(user: @admin)

    assert_no_difference [ -> { Notification.count }, -> { ActionMailer::Base.deliveries.size } ] do
      assert_no_enqueued_emails do
        recording.spotlight!(by: @member)
        recording.unspotlight!(by: @member)
      end
    end
  end
end
