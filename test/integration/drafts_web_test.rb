require "test_helper"

class DraftsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # #656 — la règle Michael du 2026-08-05 : toute suppression confirme. Un
  # brouillon n'a PAS de corbeille, donc le texte annonce le définitif.
  test "supprimer un brouillon confirme, et le texte annonce le définitif" do
    Draft.create!(hub: @hub, user: @user, kind: "message", title: "À jeter", body: "<div>x</div>")

    get drafts_path(v1: 1)
    form = css_select("[data-testid=draft-delete]").first.ancestors("form").first
    assert form, "le bouton Supprimer vit dans un formulaire"
    assert_equal I18n.t("ui.draft_delete_confirm"), form["data-turbo-confirm"],
      "sans confirmation, un clic de trop détruit un brouillon sans rattrapage"
    assert_no_match(/\AEs-tu sûr/i, form["data-turbo-confirm"].to_s,
      "la doctrine `_confirm_delete` : annoncer le PRIX, jamais « es-tu sûr ? »")
  end

  test "save a draft, then publish it to a message board" do
    assert_difference -> { Draft.count }, 1 do
      post drafts_path, params: { draft: { title: "Idée", body: "À publier plus tard" } }
    end
    draft = Draft.order(:created_at).last

    assert_difference -> { Recording.where(recordable_type: "Message").count }, 1 do
      assert_difference -> { Draft.count }, -1 do
        post publish_draft_path(draft), params: { message_board_id: @board.id }
      end
    end
    # La page du message est celle de l'app React (#293) : le brouillon publié y mène.
    message = Recording.where(recordable_type: "Message").order(:created_at).last
    assert_equal "Idée", message.title
    assert_redirected_to message_path(message)
  end

  # 1130 — the message composer's "Enregistrer le brouillon" posts message[…] here.
  test "save a draft from the message composer shape" do
    assert_difference -> { Draft.count }, 1 do
      post drafts_path, params: { message: { title: "Depuis le composer", body: "Corps trix" } }
    end
    draft = Draft.order(:created_at).last
    assert_equal "Depuis le composer", draft.title
    assert_equal "message", draft.kind
  end

  # 1130 : le composeur offre « Enregistrer le brouillon » : l'écran de rédaction est celui de l'app React
  # (#293), prouvé par `MessageEcrire.test.tsx` (enregistrer le brouillon : un corps est exigé) et, côté
  # serveur, par `api_my_project_message_write_test` (le brouillon retient tableau et catégorie).

  # --- #114 : brouillon inline depuis le composer de document ------------------

  # Le composeur d'un projet ordinaire est celui de l'app React (#294) : `Document.test.tsx` (brouillon : un
  # corps est exigé, puis retour au dossier) et `api_my_project_documents_test` (brouillon). Le composeur v1
  # reste servi pour une session Academy, où cette sonde le mesure.
  test "the document composer offers a save-as-draft button" do
    session = session_academy!(hub: @hub, user: @user)
    vault = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    get new_vault_document_path(vault)
    assert_response :success
    assert_select "[data-testid=save-draft]"
  end

  test "saving a document draft creates a Draft scoped to its vault with a defined flash" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording

    assert_difference -> { Draft.count }, 1 do
      post vault_documents_path(vault), params: {
        commit_action: "draft", document: { title: "Note interne", body: "À finir demain" }
      }
    end
    assert_redirected_to vault_path(vault)
    assert_equal I18n.t("flash.documents.draft_saved"), flash[:notice]
    assert_no_match(/translation missing/i, flash[:notice].to_s)

    draft = Draft.order(:created_at).last
    assert_equal "document", draft.kind
    assert_equal vault.id, draft.vault_recording_id
    assert_equal "Note interne", draft.title
  end

  test "a document draft appears in the drafts list and publishes back to its vault" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    post vault_documents_path(vault), params: {
      commit_action: "draft", document: { title: "Brouillon doc", body: "Contenu riche" }
    }
    draft = Draft.order(:created_at).last

    get drafts_path(v1: 1)
    assert_response :success
    assert_match "Brouillon doc", response.body

    assert_difference -> { Recording.where(recordable_type: "Document").count }, 1 do
      assert_difference -> { Draft.count }, -1 do
        post publish_draft_path(draft)
      end
    end
    document = Recording.where(recordable_type: "Document").order(:created_at).last
    assert_equal vault.id, document.parent_id
  end

  # Non-régression : publier depuis le composer de document (sans brouillon) marche toujours.
  test "publishing a document directly still works and creates no draft" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    assert_no_difference -> { Draft.count } do
      assert_difference -> { Recording.where(recordable_type: "Document").count }, 1 do
        post vault_documents_path(vault), params: { document: { title: "Publié direct", body: "Corps" } }
      end
    end
  end

  # --- #788 : continuer l'édition, destination et catégorie conservées ----------

  test "un brouillon né du composeur retient son tableau, sa catégorie et son mode" do
    category = MessageCategory.create!(bucket: @project, emoji: "💡", name: "Proposition")

    post drafts_path(message_board_id: @board.id), params: {
      message: { title: "Idée de fond", body: "<div>À creuser</div>", message_category_id: category.id },
      notify: "none"
    }
    draft = Draft.order(:created_at).last

    assert_equal @board.id, draft.message_board_recording_id, "le brouillon retombe là d'où il vient"
    assert_equal category.id, draft.message_category_id, "la catégorie choisie survit à l'enregistrement"
    assert_equal "none", draft.notify_mode
  end

  test "publier un brouillon le pose sur SON tableau avec SA catégorie, sans select" do
    category = MessageCategory.create!(bucket: @project, emoji: "💡", name: "Proposition")
    post drafts_path(message_board_id: @board.id), params: {
      message: { title: "Idée de fond", body: "<div>À creuser</div>", message_category_id: category.id }
    }
    draft = Draft.order(:created_at).last

    # La destination n'est PAS repassée en paramètre : c'est tout l'enjeu.
    assert_difference -> { Recording.where(recordable_type: "Message").count }, 1 do
      post publish_draft_path(draft)
    end
    message = Recording.where(recordable_type: "Message").order(:created_at).last
    assert_equal @board.id, message.parent_id
    assert_equal category.id, message.recordable.message_category_id
  end

  test "la liste ne redemande plus le tableau d'un brouillon qui connaît le sien" do
    post drafts_path(message_board_id: @board.id), params: { message: { title: "Situé", body: "<div>x</div>" } }

    get drafts_path(v1: 1)
    assert_response :success
    assert_select "select[name=message_board_id]", 0,
      "la destination est connue : la redemander, c'est risquer de la contredire"
    assert_select "[data-testid=draft-publish]"
    assert_select "[data-testid=draft-destination]"
  end

  test "un brouillon sans destination (avant #787) se voit encore redemander son tableau" do
    Draft.create!(hub: @hub, user: @user, kind: "message", title: "Orphelin", body: "<div>x</div>")

    get drafts_path(v1: 1)
    assert_select "select[name=message_board_id]", 1
  end

  test "rouvrir un brouillon rejoue titre, corps, catégorie et mode de notification" do
    category = MessageCategory.create!(bucket: @project, emoji: "💡", name: "Proposition")
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          message_category: category, notify_mode: "none",
                          title: "En cours", body: %(<div>Première moitié</div><video src="https://exemple.org/v.mp4"></video>))

    # Une vidéo brute : l'éditeur de l'app ne la relit pas, la v1 garde la reprise.
    get edit_draft_path(draft)
    assert_response :success
    assert_select "[data-testid=draft-title][value=?]", "En cours"
    assert_match "Première moitié", response.body
    assert_select "[data-testid=draft-category-select] option[selected][value=?]", category.id.to_s
    assert_select "input[name=notify][value=none][checked=checked]"
  end

  test "reprendre un brouillon relisible mène au composeur React de son genre" do
    message = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                            title: "À reprendre", body: "<div>corps</div>")
    get edit_draft_path(message)
    assert_redirected_to "/app/projets/#{@project.id}/messages/nouveau?tableau=#{@board.id}&brouillon=#{message.id}"

    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    document = Draft.create!(hub: @hub, user: @user, kind: "document", vault_recording: vault,
                             title: "Note", body: "<div>début</div>")
    get edit_draft_path(document)
    assert_redirected_to "/app/projets/#{@project.id}/documents/nouveau?dossier=#{vault.id}&brouillon=#{document.id}"
  end

  test "un brouillon avec un fichier joint se reprend aussi en React" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plan"), filename: "plan.txt", content_type: "text/plain")
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "Avec plan", body: %(<p>Voici</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    get edit_draft_path(draft)
    assert_redirected_to "/app/projets/#{@project.id}/messages/nouveau?tableau=#{@board.id}&brouillon=#{draft.id}"
  end

  test "un brouillon sans destination se reprend sur sa page React, hub dit ; /ouvrir/brouillon suit" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", title: "Orphelin", body: "<div>x</div>")
    get edit_draft_path(draft)
    assert_redirected_to "/app/brouillons/#{draft.id}?hub=#{@hub.id}"

    get "/ouvrir/brouillon/#{draft.id}"
    assert_redirected_to edit_draft_path(draft)
  end

  test "« Nouveau brouillon » (?ancienne=1) mène à la page React" do
    get drafts_path(ancienne: 1)
    assert_redirected_to "/app/brouillons/nouveau"
  end

  test "éditer un brouillon enregistre sans publier" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "Avant", body: "<div>corps</div>")

    assert_no_difference -> { Recording.where(recordable_type: "Message").count } do
      patch draft_path(draft), params: { draft: { title: "Après", body: "<div>corps revu</div>" } }
    end
    assert_redirected_to drafts_path
    assert_equal "Après", draft.reload.title
    assert_match "corps revu", draft.body.to_s
  end

  test "publier depuis l'écran d'édition enregistre la dernière correction" do
    category = MessageCategory.create!(bucket: @project, emoji: "📢", name: "Annonce")
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "Titre initial", body: "<div>corps</div>")

    assert_difference -> { Recording.where(recordable_type: "Message").count }, 1 do
      assert_difference -> { Draft.count }, -1 do
        patch draft_path(draft), params: {
          commit_action: "publish",
          draft: { title: "Titre corrigé", body: "<div>corps corrigé</div>", message_category_id: category.id }
        }
      end
    end
    message = Recording.where(recordable_type: "Message").order(:created_at).last
    assert_equal "Titre corrigé", message.title, "la correction de dernière minute ne reste pas au vestiaire"
    assert_equal category.id, message.recordable.message_category_id
  end

  test "un brouillon de document se rouvre lui aussi, et publie dans SON coffre" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    draft = Draft.create!(hub: @hub, user: @user, kind: "document", vault_recording: vault,
                          title: "Note", body: %(<div>début</div><video src="https://exemple.org/v.mp4"></video>))

    get edit_draft_path(draft)
    assert_response :success
    assert_select "[data-testid=draft-category-select]", 0, "un document n'a pas de catégorie de message"

    assert_difference -> { Recording.where(recordable_type: "Document").count }, 1 do
      patch draft_path(draft), params: { commit_action: "publish", draft: { title: "Note", body: "<div>fini</div>" } }
    end
    assert_equal vault.id, Recording.where(recordable_type: "Document").order(:created_at).last.parent_id
  end

  test "un brouillon d'un autre auteur ne se rouvre pas" do
    other = users(:two)
    @hub.memberships.find_or_create_by!(user: other) { |m| m.role = "member" }
    draft = Draft.create!(hub: @hub, user: other, kind: "message", message_board_recording: @board,
                          title: "Pas à moi", body: "<div>x</div>")

    get edit_draft_path(draft)
    assert_response :not_found
  end

  # La garde tient sur les DEUX portes : un écran refusé sans écriture refusée
  # laisserait passer un PATCH direct (même règle que #793 sur les messages).
  test "un brouillon d'un autre auteur ne se réécrit pas non plus" do
    other = users(:two)
    @hub.memberships.find_or_create_by!(user: other) { |m| m.role = "member" }
    draft = Draft.create!(hub: @hub, user: other, kind: "message", message_board_recording: @board,
                          title: "Pas à moi", body: "<div>x</div>")

    patch draft_path(draft), params: { draft: { title: "volé", body: "<div>y</div>" } }
    assert_response :not_found
    assert_equal "Pas à moi", draft.reload.title
  end

  test "l'encart Continuer la rédaction s'affiche sur le tableau, pour son auteur seulement" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "Laissé en plan", body: "<div>la moitié</div>")

    get message_board_path(@board, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=continue-writing]"
    assert_select "[data-testid=continue-writing-link][href=?]", edit_draft_path(draft)

    other = users(:two)
    @hub.memberships.find_or_create_by!(user: other) { |m| m.role = "member" }
    @project.project_memberships.find_or_create_by!(user: other)
    sign_in_as other
    post switch_hub_path(@hub)
    get message_board_path(@board, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=continue-writing]", 0,
      "un brouillon n'appartient qu'à son auteur : il n'a rien à faire en tête de l'écran d'un collègue"
  end

  test "l'encart Continuer la rédaction s'affiche aussi sur le coffre" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    draft = Draft.create!(hub: @hub, user: @user, kind: "document", vault_recording: vault,
                          title: "Doc en cours", body: "<div>brouillon</div>")

    get vault_path(vault, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=continue-writing-link][href=?]", edit_draft_path(draft)
  end

  test "une catégorie d'un AUTRE projet ne se colle pas sur le message publié" do
    autre = Project.create!(hub: @hub, name: "Ailleurs", kind: "circle", creator: @user)
    intruse = MessageCategory.create!(bucket: autre, emoji: "🚧", name: "Intruse")
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          message_category: intruse, title: "Suspect", body: "<div>x</div>")

    post publish_draft_path(draft)
    message = Recording.where(recordable_type: "Message").order(:created_at).last
    assert_nil message.recordable.message_category_id,
      "mieux vaut un message sans catégorie qu'un message rangé dans le référentiel d'un autre projet"
  end

  # --- #789 : partage d'un brouillon par lien, pour relecture ------------------

  test "le lien n'existe pas tant qu'on ne l'a pas demandé" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "À relire", body: "<div>x</div>")
    assert_nil draft.share_token, "un brouillon jamais donné à relire ne porte rien à deviner"

    get drafts_path(v1: 1)
    assert_select "[data-testid=draft-share]"
    assert_select "[data-testid=draft-copy-link]", 0
  end

  test "demander le lien engendre le jeton, et la liste offre « Copier le lien »" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "À relire", body: "<div>x</div>")

    post share_draft_path(draft)
    assert_redirected_to drafts_path
    assert draft.reload.share_token.present?

    get drafts_path(v1: 1)
    assert_select "[data-testid=draft-copy-link]"
    assert_select "[data-testid=draft-share]", 0
  end

  test "redemander le lien rend le MÊME jeton" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "À relire", body: "<div>x</div>")

    post share_draft_path(draft)
    premier = draft.reload.share_token
    post share_draft_path(draft)

    assert_equal premier, draft.reload.share_token,
      "un jeton qui change à chaque clic tuerait le lien déjà envoyé"
  end

  test "un membre du projet ouvre le lien et lit le brouillon" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "Annonce à relire", body: "<div>Le corps qu'on donne à relire</div>")
    draft.share!

    lecteur = users(:two)
    @hub.memberships.find_or_create_by!(user: lecteur) { |m| m.role = "member" }
    @project.project_memberships.find_or_create_by!(user: lecteur)
    sign_in_as lecteur
    post switch_hub_path(@hub)

    get shared_draft_path(draft.share_token)
    assert_redirected_to "/app/brouillons/partage/#{draft.share_token}?hub=#{@hub.id}"
  end

  test "la liste v1 renvoie vers la liste React, et garde le message du geste" do
    get drafts_path
    assert_redirected_to "/app/brouillons"
  end

  test "un refus d'enregistrement garde son alerte jusqu'à l'écran affiché" do
    assert_no_difference -> { Draft.count } do
      post drafts_path, params: { draft: { title: "Vide", body: "" } }
    end
    assert_redirected_to drafts_path(v1: 1)
    follow_redirect!
    assert_response :success
    attendu = Draft.new(user: @user, hub: @hub, kind: "message", title: "Vide", body: "").tap(&:valid?).errors.full_messages.to_sentence
    assert attendu.present?
    assert_includes response.body, CGI.escapeHTML(attendu)
  end

  test "un membre du hub SANS accès au projet reçoit un 404" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "Confidentiel", body: "<div>x</div>")
    draft.share!

    etranger = users(:two)
    @hub.memberships.find_or_create_by!(user: etranger) { |m| m.role = "member" }
    # Pas de project_membership : le projet est `invite_only` par défaut.
    refute Project.accessible_to(etranger, @hub).exists?(id: @project.id)
    sign_in_as etranger
    post switch_hub_path(@hub)

    get shared_draft_path(draft.share_token)
    assert_response :not_found
    assert_no_match "Confidentiel", response.body
  end

  test "un jeton bidon reçoit un 404" do
    get shared_draft_path("pas-un-jeton")
    assert_response :not_found
  end

  test "un jeton vide ne rend pas le premier brouillon venu" do
    Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                  title: "Jamais partagé", body: "<div>x</div>")

    assert_nil Draft.shared_with(nil)
    assert_nil Draft.shared_with("")
    assert_nil Draft.shared_with("   ")
  end

  test "un brouillon sans destination ne s'ouvre pas, même avec son jeton" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", title: "Orphelin", body: "<div>x</div>")
    draft.share!

    get shared_draft_path(draft.share_token)
    assert_response :not_found
  end

  test "le lien ne traverse pas les hubs" do
    draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                          title: "Wallonie seulement", body: "<div>x</div>")
    draft.share!

    # Même utilisateur, même jeton — mais la session est posée sur l'AUTRE hub.
    autre_hub = hubs(:catalunya)
    post switch_hub_path(autre_hub)
    get shared_draft_path(draft.share_token)
    assert_response :not_found
  end

  test "partager le brouillon d'un autre auteur est refusé" do
    autre = users(:two)
    @hub.memberships.find_or_create_by!(user: autre) { |m| m.role = "member" }
    draft = Draft.create!(hub: @hub, user: autre, kind: "message", message_board_recording: @board,
                          title: "Pas à moi", body: "<div>x</div>")

    post share_draft_path(draft)
    assert_response :not_found
    assert_nil draft.reload.share_token
  end

  test "un document partagé renvoie lui aussi vers la page de relecture React" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    draft = Draft.create!(hub: @hub, user: @user, kind: "document", vault_recording: vault,
                          title: "Doc à relire", body: "<div>corps du doc</div>")
    draft.share!

    get shared_draft_path(draft.share_token)
    assert_redirected_to "/app/brouillons/partage/#{draft.share_token}?hub=#{@hub.id}"
  end
end
