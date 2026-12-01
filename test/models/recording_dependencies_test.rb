require "test_helper"

# #1004 — ce que devient tout ce qui pointe un `Recording` quand ce Recording
# part POUR DE BON.
#
# Le geste courant est `trash!`, qui ne touche à rien : le défaut est donc
# latent et ne mord qu'aux chemins rares — purge de corbeille (`TrashPurgeJob`),
# suppression d'un hub, purge d'objets de test en prod, droit à l'effacement.
# C'est exactement pour ça qu'il s'est installé deux fois : une première fois
# sur `notifications`/`bubble_ups`, une seconde sur les six FK réparées ici.
#
# Le premier test est donc une SONDE et non un correctif ponctuel : il énumère
# toutes les clés étrangères qui pointent `recordings` et exige de chacune une
# politique de suppression EXPLICITE. La prochaine table qui pointera la spine
# sans rien déclarer fera rougir la suite le jour de son écriture, pas le jour
# d'une purge en production.
class RecordingDependenciesTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @author = users(:one)
    @other = users(:two)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
  end

  def compose(recordable, titre, parent: nil)
    Recording.compose!(bucket: @project, creator: @author, parent: parent,
                       recordable: recordable, title: titre)
  end

  # ── La sonde ────────────────────────────────────────────────────────────

  # Une FK vers `recordings` est « couverte » de deux façons, et de deux
  # seulement : la base sait quoi faire (`ON DELETE CASCADE`/`SET NULL`), ou
  # `Recording` déclare l'association avec un `dependent:`. Tout le reste est
  # une `PG::ForeignKeyViolation` qui attend son heure.
  test "toute clé étrangère vers recordings déclare une politique de suppression" do
    decouvertes = fks_vers_recordings.reject { |table, fk| politique_pour(table, fk) }

    assert_empty decouvertes.map { |table, fk| "#{table}.#{fk.column}" },
                 "ces FK pointent la spine sans dire ce qui leur arrive quand un Recording est détruit — " \
                 "déclarer un `dependent:` sur Recording, ou un `on_delete:` sur la FK"
  end

  # Le pendant du test ci-dessus : il vérifie qu'une politique EXISTE, celui-ci
  # verrouille laquelle. `delete_all` sur les annexes sans vie propre,
  # `nullify` sur les brouillons (ils portent du texte écrit par quelqu'un).
  test "les annexes sans vie propre partent en delete_all, les brouillons en nullify" do
    attendu = {
      recording_visits: :delete_all,
      checkin_optouts: :delete_all,
      question_participants: :delete_all,
      forward_message_ids: :delete_all,
      message_board_drafts: :nullify,
      vault_drafts: :nullify
    }

    attendu.each do |nom, politique|
      reflection = Recording.reflect_on_association(nom)
      assert reflection, "Recording ne déclare plus #{nom}"
      assert_equal politique, reflection.options[:dependent], "politique changée pour #{nom}"
    end
  end

  # ── Le défaut d'origine ─────────────────────────────────────────────────

  test "un Recording VISITÉ se détruit sans erreur et ne laisse aucune visite orpheline" do
    board = compose(MessageBoard.new, "Annonces")
    message = compose(Message.new, "Bonjour", parent: board)
    RecordingVisit.touch_visit(user: @author, recording: message)
    RecordingVisit.touch_visit(user: @other, recording: message)
    assert_equal 2, RecordingVisit.where(recording_id: message.id).count

    assert_difference -> { RecordingVisit.count }, -2 do
      message.destroy
    end
    assert_equal 0, RecordingVisit.where(recording_id: message.id).count
  end

  # La cascade parent → enfant emprunte le même chemin : détruire le tableau
  # doit emporter les visites de SES messages, pas seulement les siennes.
  test "la cascade parent -> enfant emporte aussi les visites des enfants" do
    board = compose(MessageBoard.new, "Annonces")
    message = compose(Message.new, "Bonjour", parent: board)
    RecordingVisit.touch_visit(user: @author, recording: board)
    RecordingVisit.touch_visit(user: @author, recording: message)

    assert_difference -> { RecordingVisit.count }, -2 do
      board.destroy
    end
  end

  # ── Les cinq autres FK découvertes par la sonde ─────────────────────────

  test "détruire une question emporte ses opt-outs et sa sélection d'interrogés" do
    questionnaire = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @author).root_recording
    question = compose(Question.new(frequency: "weekly"), "Sur quoi tu bosses ?", parent: questionnaire)
    CheckinOptout.create!(question_recording: question, user: @other)
    QuestionParticipant.create!(question_recording: question, user: @author)

    assert_difference [ -> { CheckinOptout.count }, -> { QuestionParticipant.count } ], -1 do
      question.destroy
    end
  end

  test "détruire un transfert emporte les Message-ID de son fil" do
    inbox = compose(Inbox.new, "Boîte de réception")
    forward = compose(InboxForward.new(from_name: "Alice", from_email: "alice@exemple.cat", subject: "Devis"),
                      "Devis", parent: inbox)
    ForwardMessageId.remember(forward, "<un@mail.exemple.cat>")

    assert_difference -> { ForwardMessageId.count }, -1 do
      forward.destroy
    end
  end

  # Le seul cas où `delete_all` serait une faute : un brouillon est du texte
  # écrit par quelqu'un, et détruire sa destination ne doit pas l'emporter.
  # Il devient « sans domicile » (`Draft#homeless?`), état que le modèle ET le
  # job d'échéance connaissent déjà.
  test "détruire un tableau de messages délie les brouillons sans les détruire" do
    board = compose(MessageBoard.new, "Annonces")
    vault = compose(Vault.new, "Docs")
    brouillon = Draft.create!(user: @author, hub: @hub, kind: "message", title: "En cours",
                              body: "<div>Pas fini</div>", message_board_recording: board)
    doc = Draft.create!(user: @author, hub: @hub, kind: "document", title: "Note",
                        body: "<div>Pas fini non plus</div>", vault_recording: vault)

    assert_no_difference -> { Draft.count } do
      board.destroy
      vault.destroy
    end

    assert_nil brouillon.reload.message_board_recording_id
    assert_nil doc.reload.vault_recording_id
    assert brouillon.homeless?, "un brouillon délié est sans destination"
  end

  private

  def fks_vers_recordings
    conn = ActiveRecord::Base.connection
    conn.tables.flat_map { |table| conn.foreign_keys(table).map { |fk| [ table, fk ] } }
        .select { |_table, fk| fk.to_table == "recordings" }
  end

  # `dependent:` déclaré sur Recording, ou `on_delete:` porté par la FK.
  def politique_pour(table, fk)
    return true if fk.on_delete.present?

    Recording.reflect_on_all_associations.any? do |reflection|
      next false if reflection.belongs_to? || reflection.through_reflection?

      reflection.options[:dependent].present? &&
        reflection.klass.table_name == table &&
        reflection.foreign_key.to_s == fk.column.to_s
    rescue NameError # association polymorphe : pas de FK en base, hors sujet ici
      false
    end
  end
end
