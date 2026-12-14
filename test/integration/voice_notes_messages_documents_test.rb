require "test_helper"

# ISC-594 (parité basecamp.com/5 — « Voicenote support everywhere you can type »).
# Le micro existait au chat, aux pings et aux commentaires ; il manquait aux deux
# composeurs longs — message et document. Ces tests prouvent le contrat serveur :
# permit + persistance à la publication ET à la correction, remplacement/retrait
# à l'édition, et le lecteur rendu sur la page de lecture. La capture MediaRecorder
# elle-même est côté client (Playwright) — ici on vérifie ce que le serveur promet.
class VoiceNotesMessagesDocumentsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub  = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  def audio_upload
    fixture_file_upload("voice-note.webm", "audio/webm")
  end

  def board
    @board ||= @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  def vault
    @vault ||= @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  # --- Message ---------------------------------------------------------------

  test "publier un message avec une note vocale l'attache et la page la joue" do
    post message_board_messages_path(board), params: {
      message: { title: "Compte-rendu du cercle", body: "<div>Écoutez plutôt</div>", voice_note: audio_upload }
    }
    message = Recording.find_by!(title: "Compte-rendu du cercle")
    assert message.recordable.voice_note.attached?, "le message publié doit porter sa note vocale"
    # La page du message est celle de l'app React (#293) : « la page la joue » se prouve dans
    # `api_my_project_message_write_test` (la page rend la note) et `Message.test.tsx` (lecteur audio).
    assert_redirected_to message_path(message)
  end

  # Le micro du composeur est celui de l'app React (#293) : `MessageEcrire.test.tsx` (La note vocale du message).
  test "la correction d'un message sans note passe par React" do
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Sujet")
    # Sans note vocale, la correction vit dans l'app React ; avec une note, elle
    # reste dans la v1 (voir le test suivant).
    get edit_message_path(message)
    assert_redirected_to "/app/projets/#{@project.id}/messages/#{message.id}/modifier"
  end

  test "corriger un message attache une note vocale, puis la case la retire" do
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Sujet")

    patch message_path(message), params: { message: { voice_note: audio_upload } }
    assert message.recordable.reload.voice_note.attached?, "la correction doit attacher la note"

    # La page d'édition montre alors la note existante et la case « Retirer »…
    get edit_message_path(message)
    assert_select "[data-testid=voice-note-player]"
    assert_select "[data-testid=remove-voice-note]"

    # …et la case cochée la purge sans rien mettre à la place.
    patch message_path(message), params: { message: { remove_voice_note: "1" } }
    assert_not message.recordable.reload.voice_note.attached?, "la case « Retirer » doit purger la note"
  end

  # --- Document --------------------------------------------------------------

  test "publier un document avec une note vocale l'attache et la page la joue" do
    post vault_documents_path(vault), params: {
      document: { title: "Procédure d'accueil", body: "<div>Le corps</div>", voice_note: audio_upload }
    }
    document = Recording.find_by!(title: "Procédure d'accueil")
    assert document.recordable.voice_note.attached?, "le document publié doit porter sa note vocale"

    # La page du document est celle de l'app React (#294) : « la page la joue » se prouve dans
    # `api_my_project_documents_test` (la page rend `note_vocale`) et `Document.test.tsx` (lecteur audio).
    assert_redirected_to document_path(document)
  end

  # Le micro du composeur est celui de l'app React (#294) : `Document.test.tsx` (La note vocale du document).
  test "la correction d'un document sans note passe par React" do
    document = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                                  recordable: Document.new, title: "Procédure")
    get edit_document_path(document)
    assert_redirected_to "/app/projets/#{@project.id}/documents/document/#{document.id}/modifier"
  end

  test "corriger un document attache une note vocale, puis la case la retire" do
    document = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                                  recordable: Document.new, title: "Procédure")

    patch document_path(document), params: { document: { title: "Procédure", body: "<div>Corps</div>", voice_note: audio_upload } }
    assert document.recordable.reload.voice_note.attached?, "la correction doit attacher la note"

    get edit_document_path(document)
    assert_select "[data-testid=voice-note-player]"
    assert_select "[data-testid=remove-voice-note]"

    patch document_path(document), params: { document: { title: "Procédure", body: "<div>Corps</div>", remove_voice_note: "1" } }
    assert_not document.recordable.reload.voice_note.attached?, "la case « Retirer » doit purger la note"
  end

  # --- Brouillons (limite assumée) -------------------------------------------

  test "enregistrer un brouillon de document ignore la note vocale sans casser" do
    # Le modèle Draft n'a que titre + corps : la note ne survit qu'à la
    # publication directe. Le chemin brouillon ne doit ni la garder ni planter.
    assert_difference -> { Draft.count }, 1 do
      post vault_documents_path(vault), params: {
        commit_action: "draft",
        document: { title: "Brouillon parlé", body: "<div>Corps</div>", voice_note: audio_upload }
      }
    end
    assert_redirected_to vault_path(vault)
  end
end
