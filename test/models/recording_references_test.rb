require "test_helper"

# ISC-46 — References: a recording whose body links another recording records a
# reference, surfaced on the target ("mentioned in …"). Hub-scoped.
class RecordingReferencesTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other = hubs(:catalunya)
    @author = users(:one)
    @project = Project.create!(hub: @hub, name: "Réf", kind: "circle", creator: @author)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @author)
    @target = make_message("Cible importante")
  end

  test "a comment linking another message creates a reference shown on the target" do
    source = make_message("Source")
    source.comment!(creator: @author, body: "Voir aussi /messages/#{@target.id} pour le contexte.")

    comment = source.comments.last
    assert RecordingReference.exists?(source_recording: comment, target_recording: @target)
    assert_includes @target.referencing_recordings, comment
  end

  test "a message body linking another message creates a reference" do
    source = make_message("Avec lien", body: "Cf <a href=\"/messages/#{@target.id}\">la cible</a>")
    assert_includes @target.referencing_recordings, source
  end

  test "references never cross hubs" do
    other_project = Project.create!(hub: @other, name: "X", kind: "circle", creator: @author)
    other_board = other_project.install_tool!(kind: "message_board", name: "A", creator: @author)
    foreign = Recording.compose!(bucket: other_project, creator: @author, parent: other_board.root_recording,
                                 recordable: Message.new, title: "Étranger")
    foreign.recordable.update!(body: "lien /messages/#{@target.id}")
    foreign.sync_references!
    refute_includes @target.referencing_recordings, foreign
  end

  test "self-references are ignored and sync is idempotent" do
    source = make_message("Self", body: "see /messages/#{@target.id}")
    assert_no_difference -> { RecordingReference.count } do
      source.sync_references! # re-run
    end
    refute RecordingReference.exists?(source_recording: source, target_recording: source)
  end

  # #651 — ce que l'ancienne version ne faisait pas.

  test "un lien vers une TÂCHE compte — le motif est dérivé de la table de deep-link" do
    set = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @author).root_recording
    liste = Recording.compose!(bucket: @project, creator: @author, parent: set, recordable: Todolist.new, title: "L")
    tache = Recording.compose!(bucket: @project, creator: @author, parent: liste, recordable: Todo.new, title: "T")

    source = make_message("Vers la tâche", body: "cf /todos/#{tache.id}")

    assert_includes tache.referencing_recordings, source,
      "le motif en dur ne connaissait que /messages, /documents, /recordings : " \
      "un lien vers une TÂCHE — le cas même du thread--backlinks — ne créait rien"
    assert_includes Recording::REFERENCE_SEGMENTS, "todos"
    assert_includes Recording::REFERENCE_SEGMENTS, "cards"
  end

  test "les NOTES d'une tâche comptent, pas seulement les `body`" do
    set = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @author).root_recording
    liste = Recording.compose!(bucket: @project, creator: @author, parent: set, recordable: Todolist.new, title: "L")
    tache = Recording.compose!(bucket: @project, creator: @author, parent: liste, recordable: Todo.new, title: "T")

    tache.recordable.update!(notes: "détails : /messages/#{@target.id}")

    assert_includes @target.referencing_recordings, tache,
      "`recordable.try(:body)` ratait tout champ riche nommé autrement — une tâche n'a pas de `body`"
  end

  test "la synchronisation est AUTOMATIQUE à l'écriture comme à l'édition" do
    autre = make_message("Autre cible")
    source = make_message("Évolutive", body: "cf /messages/#{@target.id}")
    # Aucun `sync_references!` manuel dans ce test au-delà de la fabrique : c'est
    # le rappel `after_save_commit` de Recordable qui travaille.
    assert_includes @target.referencing_recordings, source

    source.recordable.update!(body: "cf /messages/#{autre.id}")

    assert_includes autre.referencing_recordings, source, "le nouveau lien est enregistré"
    refute_includes @target.referencing_recordings, source,
      "et l'ANCIEN part : une référence est un fait sur l'état actuel du corps, " \
      "pas une trace de son histoire"
  end

  test "le rattrapage à froid reconstruit ce qui manquait (rake references:backfill)" do
    source = make_message("Historique", body: "cf /messages/#{@target.id}")
    # L'état d'avant #651 : des corps écrits, aucune référence enregistrée.
    RecordingReference.delete_all
    refute_includes @target.reload.referencing_recordings, source

    # Le geste EXACT que boucle la tâche rake.
    Recording.find_each(&:sync_references!)

    assert_includes @target.reload.referencing_recordings, source
  end

  test "les références entrantes sont filtrées par la visibilité du LECTEUR" do
    lecteur = users(:two) # membre ordinaire du hub, pas admin
    ouvert = make_message("Depuis un projet ouvert", body: "cf /messages/#{@target.id}")
    @project.update!(access: "all_access")

    ferme = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @author, access: "invite_only")
    board = ferme.install_tool!(kind: "message_board", name: "A", creator: @author).root_recording
    secret = Recording.compose!(bucket: ferme, creator: @author, parent: board,
                                recordable: Message.new, title: "Depuis un projet fermé")
    secret.recordable.update!(body: "cf /messages/#{@target.id}")

    visibles = @target.visible_references_for(lecteur, @hub)

    assert_includes visibles, ouvert
    refute_includes visibles, secret,
      "« You only see references from projects you have access to » — filtré en SQL"
    assert_includes @target.referencing_recordings, secret,
      "la référence EXISTE : c'est l'AFFICHAGE qui la tait, pas l'enregistrement"
  end

  private

  def make_message(title, body: "corps")
    rec = Recording.compose!(bucket: @project, creator: @author, parent: @board.root_recording,
                             recordable: Message.new, title: title)
    rec.recordable.update!(body: body)
    rec.sync_references!
    rec
  end
end
