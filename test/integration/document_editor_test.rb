require "test_helper"

# ISC-147 — l'éditeur de document : on écrit DANS le titre, on ne remplit pas un
# champ. Ni étiquette, ni bordure, un texte d'attente à la place du libellé — et
# la même chose à la création comme à la modification, qui divergeaient.
class DocumentEditorTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    # Le composeur d'un projet ordinaire est celui de l'app React (#294) : `Document.test.tsx` (titre nommé,
    # éditeur nommé, brouillon, programmation) et `api_my_project_documents_test` (le composeur). Le composeur v1,
    # encore servi pour une session Academy, garde ses sondes de structure ci-dessous.
    @session = session_academy!(hub: @hub, user: @user)
    @vault_academy = @session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  test "le champ titre n'a ni étiquette ni bordure, et porte un texte d'attente" do
    get new_vault_document_path(@vault_academy)
    assert_response :success

    field = css_select("[data-testid='document-title']").first
    assert field.present?
    assert_equal "Donne un titre à ce document…", field["placeholder"]
    assert_no_match(/\bborder(?!-0)/, field["class"], "le champ ne doit pas être bordé")
    assert_match(/text-3xl/, field["class"], "grande typographie")

    # L'étiquette quitte l'écran, pas l'arbre d'accessibilité.
    assert_equal "Titre", field["aria-label"]
    assert_select "label", text: /\ATitre\z/, count: 0
  end

  # Le piège maison : un champ riche enveloppé dans un <label> y perd le focus
  # (relevé sur Trix, la prudence vaut pour Lexxy). La règle ne vaut que pour
  # l'éditeur et le titre — les cases et boutons radio du bloc « prévenir… »,
  # eux, DOIVENT rester dans leur label (c'est ce qui rend le libellé
  # cliquable), donc on ne balaie pas tout le formulaire.
  test "ni l'éditeur ni le titre ne sont enveloppés dans un label" do
    get new_vault_document_path(@vault_academy)
    assert_select "label lexxy-editor", 0
    assert_select "label [data-testid='document-title']", 0
  end

  test "le titre reste saisissable et publie le document" do
    assert_difference -> { Document.count }, 1 do
      post vault_documents_path(@vault), params: { document: { title: "Charte du cercle", body: "<div>Les règles</div>" } }
    end
    # La page du document est celle de l'app React (#294) : `Document.test.tsx` (titre en h1, focus, annonce).
    document = Recording.where(recordable_type: "Document").order(:created_at).last
    assert_equal "Charte du cercle", document.title
    assert_redirected_to document_path(document)
    get document_path(document)
    assert_redirected_to "/app/projets/#{@project.id}/documents/document/#{document.id}"
  end

  test "l'écran de modification est celui de l'app React" do
    document = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                  recordable: Document.new, title: "Charte")

    get edit_document_path(document)
    assert_redirected_to "/app/projets/#{@project.id}/documents/document/#{document.id}/modifier"
  end

  # L'éditeur est bien monté, avec son texte d'attente — et, depuis le mandat
  # 2026-08-17 (ISC-600), c'est l'éditeur PARTAGÉ Lexxy : contrairement à Trix,
  # sa barre est rendue PAR LE SERVEUR (shared/_editor_toolbar), en FRÈRE posé
  # avant lui — une probe d'intégration peut donc enfin l'épingler.
  test "l'éditeur est monté avec son texte d'attente et sa barre complète" do
    get new_vault_document_path(@vault_academy)
    assert_select "lexxy-editor[toolbar=document_body_toolbar]", 1
    assert_select "lexxy-editor[placeholder=?]", "Écris ton document ici…"
    assert_select "lexxy-toolbar#document_body_toolbar" do
      assert_select "[data-testid=editor-format-table]", 1
      assert_select "[data-testid=editor-format-code]", 1
    end
  end
end
