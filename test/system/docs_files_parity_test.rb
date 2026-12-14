require "application_system_test_case"

# Vérification de PARITÉ Docs & Files (issue #9, ISC-146→160) — écran Basecamp 5.
#
# Ce test n'implémente RIEN : il PROUVE l'état réel de Docs & Files (base livrée,
# mergée par la passe nocturne) en exerçant chaque état vérifiable au navigateur
# (desktop + mobile) et en capturant des screenshots par état. La checklist
# PASS/GAP par ISC vit dans le corps de la PR ; ici on produit les preuves.
#
# Parité = fonction & structure, JAMAIS la langue : les libellés Basecamp
# « Start a new doc » / « Upload files » sont rendus en FR d'après le design
# (« Nouveau document » / « Téléverser ») — cf. CLAUDE.md § « Design = source FR ».
#
# Ce qui n'est PAS pilotable en UI (affordances jamais câblées : preview modal,
# multi-sélection, onglets/tri/filtre, versions de fichier, download dossier, form
# de lien cloud) est prouvé indirectement (contrats serveur + inspection des routes)
# et signalé comme GAP dans la PR — jamais faussement coché.
class DocsFilesParityTest < ApplicationSystemTestCase
  setup do
    @user  = users(:one)
    @other = users(:two)
    # Le hub que le contrôleur choisit par défaut (première membership) — robuste.
    @hub = @user.memberships.order(:created_at, :id).first.hub

    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)

    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording

    # Le composeur et la page d'un document d'un projet ordinaire sont ceux de l'app React (#294) : leurs
    # preuves sont `Document.test.tsx` et `api_my_project_documents_test`. Ce banc mesure donc la v1 dans une
    # session Academy, dont les pages de document restent servies.
    @session = session_academy!(hub: @hub, user: @user)
    @session.project_memberships.create!(user: @other)
    @vault_session = @session.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  # ---- helpers -------------------------------------------------------------

  def vault!
    visit vault_path(@vault, ancienne: 1)
    assert_selector "h1", text: @vault.title, wait: ATTENTE_SERVEUR
  end

  # Le menu « + Nouveau » est un `<details>`.
  #
  # #1094 — CE HELPER FORÇAIT `open = true` EN JS, et c'est exactement ce que la
  # parade de #1074 interdit : « il n'ouvre PAS un panneau en posant l'état à la
  # main (ce qui ne teste plus le bouton, seulement le CSS) ». Le constat qui l'a
  # motivé — « selenium ne clique pas le summary de façon fiable » — est juste ;
  # sa conclusion ne l'était pas. `ouvrir_le_tiroir!` clique le VRAI `<summary>`
  # par `js_click` (qui vérifie d'abord le hit-testing réel, donc plus strict que
  # `.click`) puis EXIGE l'attribut `open` : un menu qui ne s'ouvre pas rougit
  # désormais là où il casse, au lieu d'échouer plus loin sur son contenu.
  def open_new_menu
    ouvrir_le_tiroir! "[data-testid='vault-new-menu']"
    find("[data-testid='vault-new-menu']")
  end

  # Remplit l'éditeur partagé (Lexxy, ISC-600) de façon déterministe via son
  # API — send_keys ne synchronise pas toujours avant un submit. On attend
  # d'abord la PROMOTION du custom element (l'import de Lexxy est dynamique) :
  # poser `.value` sur un élément non promu crée une propriété propre qui
  # masquerait l'accesseur de la classe à l'upgrade.
  def fill_rich_editor(text)
    # #1094 — la promotion du custom element se mesure sur le nœud que le script
    # touche (`[contenteditable]`), pas sur son enveloppe, et sous le seuil
    # PARTAGÉ : `wait: 10` était la moitié d'`ATTENTE_SERVEUR`, donc un seuil qui
    # diverge — ce que CLAUDE.md interdit explicitement.
    editeur_pret!
    assert_selector "lexxy-editor .lexxy-editor__content", wait: ATTENTE_SERVEUR
    # #1350 — la capture vit sous la reprise partagée : la promotion du custom
    # element REMPLACE le nœud, et c'est exactement la fenêtre visée ici.
    sur_le_noeud_vivant!("éditeur riche du document") do
      page.execute_script("arguments[0].value = arguments[1]", find("lexxy-editor"), "<div>#{text}</div>")
    end
    # On ne rend la main qu'une fois le texte VISIBLE dans l'éditeur : cliquer
    # un submit pendant que Lexical applique la valeur, c'est poster du vide.
    assert_selector "lexxy-editor .lexxy-editor__content", text: text, wait: ATTENTE_SERVEUR
  end

  def seed_document(title, body: "<div>Contenu</div>", session: false)
    doc = Recording.compose!(bucket: session ? @session : @project, creator: @user, parent: session ? @vault_session : @vault,
      recordable: Document.new, title: title)
    doc.recordable.update!(body: body)
    doc
  end

  # ---- ISC-146 / 147 : menu « + New… » + éditeur de document ---------------

  test "the + New menu groups doc / cloud link / upload / folder; the doc editor exposes a rich body with Post and Save-a-draft (ISC-146/147)" do
    sign_in_as @user
    vault!

    # ISC-146 — le menu « + Nouveau » regroupe les entrées de création sous une
    # seule affordance (Start a new doc / Upload files / Make a new folder / link
    # to files from…), rendues FR d'après le design.
    within open_new_menu do
      assert_selector "[data-testid='vault-new-document']", text: "Nouveau document"
      assert_selector "[data-testid='vault-new-cloud-link']", text: "Lien cloud"
      assert_selector "[data-testid='vault-upload-form'] input[type='file']", visible: :all
      assert_button "Téléverser"
      assert_selector "[data-testid='vault-folder-form'] input[name='folder[title]']", visible: :all
    end
    screenshot_responsive "docsfiles-01-new-menu"

    # ISC-147 — éditeur de document : titre + corps riche (Trix/ActionText),
    # « Post this doc » (Créer) + « Save a draft » (Enregistrer le brouillon). On
    # navigue directement (la cible du lien du menu est déjà assertée ci-dessus) —
    # cliquer un lien dans un <details> ouvert en JS est peu fiable sous selenium.
    visit new_vault_document_path(@vault_session)
    assert_selector "h1", text: "Nouveau document", wait: ATTENTE_SERVEUR
    assert_field "document[title]"
    assert_selector "lexxy-editor"                     # l'éditeur riche partagé (Lexxy, ISC-600)
    assert_selector "lexxy-toolbar [data-testid='editor-format-table']" # …avec sa barre complète
    assert_button "Créer"                              # « Post this doc »
    assert_selector "[data-testid='save-draft']"       # « Save a draft »
    screenshot_responsive "docsfiles-02-doc-editor"
  end

  # ---- ISC-147 / 148 : publication + anti-clients --------------------------

  test "posting a document creates a recording and shows it; the composer carries no Basecamp client-visibility block (ISC-147/148)" do
    sign_in_as @user
    visit new_vault_document_path(@vault_session)
    assert_selector "h1", text: "Nouveau document", wait: ATTENTE_SERVEUR

    # ISC-148 (anti-clients) — le composer n'expose AUCUN bloc « Who should see this? »
    # ni option client : la visibilité projet est implicite. (Le notify-chooser serveur
    # « When I post this, notify… » n'est PAS rendu ici — GAP UI signalé dans la PR.)
    assert_no_text(/Who should see this/i)
    assert_no_text(/only the client/i)

    # #1094 — `js_fill` / `js_click` : la frappe et le clic synthétiques se
    # perdent sous plusieurs Chrome headless (#1073), et un titre à moitié saisi
    # fait échouer la publication, qu'on accuse alors.
    js_fill "document[title]", "Charte du jardin"
    fill_rich_editor "Les principes de conception."
    js_click :button, "Créer"

    # → page du document publié (recordable standard).
    assert_selector "h1", text: "Charte du jardin", wait: ATTENTE_SERVEUR
    assert_text "Les principes de conception."
    doc = Recording.find_by(title: "Charte du jardin")
    assert doc, "le document publié est un recording"
    assert_equal "Document", doc.recordable_type
    screenshot_responsive "docsfiles-03-doc-posted"
  end

  # ---- ISC-159 : brouillons ------------------------------------------------

  test "Save a draft stores the document as a draft scoped to the vault instead of posting it (ISC-159)" do
    sign_in_as @user
    visit new_vault_document_path(@vault_session)
    editeur_pret!
    js_fill "document[title]", "Idée de doc"
    fill_rich_editor "Notes de travail."                        # Draft valide le corps (presence)

    before = @user.drafts.count
    # Deux submits dans le form (Créer / Enregistrer le brouillon) : on cible le
    # brouillon par son libellé exact pour soumettre commit_action=draft.
    js_click :button, "Enregistrer le brouillon"
    assert_selector "h1", text: @vault_session.title, wait: ATTENTE_SERVEUR       # retour au vault (pas publié)

    assert_equal before + 1, @user.drafts.reload.count
    draft = @user.drafts.order(:created_at).last
    assert_equal "document", draft.kind
    assert_equal @vault_session.id, draft.vault_recording_id        # brouillon rattaché au vault (ISC-47)
    assert_nil Recording.find_by(title: "Idée de doc")      # rien de publié
    screenshot_responsive "docsfiles-04-draft-saved"
  end

  # ---- ISC-149 / 158 : upload + téléchargement fichier ---------------------

  test "an uploaded file renders as a downloadable vault item with its caption; the upload form is multipart (ISC-149/158)" do
    # L'attach navigateur d'un input file caché dans un <details> est instable sous
    # selenium (make_visible aléatoire). Le POST bout-en-bout a été observé fonctionnel
    # après le correctif `multipart:` (Upload créé + blob stocké dans les logs) ; on le
    # marque « vérifié indirectement » et on prouve ici, de façon DÉTERMINISTE, ce qui
    # relève de la parité écran : le rendu de l'item + le lien de téléchargement + le
    # fait que le formulaire d'upload est bien multipart (sinon le fichier ne part pas).
    up = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
      recordable: Upload.new(caption: "Plan de masse"), title: "avatar.png")
    up.recordable.file.attach(
      io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
      filename: "avatar.png", content_type: "image/png")

    sign_in_as @user
    vault!

    # ISC-149 — le fichier apparaît (nom + légende). #970 : son NOM est un lien
    # vers sa page (il ouvrait la lightbox, qui ne montre que le fichier) ; le
    # déclencheur d'aperçu, lui, vit désormais sur la vignette.
    assert_selector "a[data-testid='vault-item-title'][href='#{upload_path(up)}']", text: "avatar.png"
    assert_selector "[data-testid='vault-preview']"
    assert_text "Plan de masse"

    # ISC-149 — le formulaire « Upload files » est bien multipart (correctif signalé :
    # sans quoi le fichier n'était jamais transmis → 400).
    within open_new_menu do
      assert_selector "form[data-testid='vault-upload-form'][enctype='multipart/form-data']",
        visible: :all
    end
    screenshot_responsive "docsfiles-05-upload"
  end

  # ---- ISC-153 : dossiers (nested vault, navigation — pas d'expansion inline)

  test "creating a folder adds a nested vault opened on its own page — no inline expansion, no Keep-folders-open, no colour (ISC-153)" do
    sign_in_as @user
    vault!
    open_new_menu

    within "[data-testid='vault-folder-form']" do
      js_fill "folder[title]", "Photos"
      js_click :button, "Créer"
    end
    # POST → redirection vers le MÊME vault : on attend l'apparition de la carte dossier
    # (re-render) avant d'interroger la base (évite la course commit/lecture).
    assert_link "Photos", wait: ATTENTE_SERVEUR                           # rendu comme une carte

    folder = @vault.children.where(recordable_type: "Vault").order(:created_at).last
    assert folder, "le dossier est un Vault imbriqué (pattern recordable)"
    screenshot_responsive "docsfiles-06-folder"

    # ISC-153 — le dossier ouvre SA PROPRE page (navigation pleine), ce n'est PAS une
    # expansion inline ; aucun toggle « Keep folders open », aucune couleur de dossier.
    assert_no_selector "[data-testid='vault-new-menu'] input[type='color']"
    js_click :link, "Photos"
    assert_selector "h1", text: "Photos", wait: ATTENTE_SERVEUR
    assert_current_path vault_path(folder, ancienne: 1)
    screenshot_responsive "docsfiles-06-folder-open"
  end

  # ---- ISC-156 / 160 : lien public + spine sur la page document ------------

  test "a document surfaces the shared spine inline — Get-a-public-link mints a copyable URL, boosts are present (ISC-156/160)" do
    doc = seed_document("Note publique", session: true)
    sign_in_as @user
    visit document_path(doc)
    assert_selector "h1", text: "Note publique", wait: ATTENTE_SERVEUR

    # ISC-160 — le boost (spine partagée) est surfacé sur la page de l'item.
    #
    # #1094 — CE ROUGE N'AVAIT RIEN D'INTERMITTENT. Le banc cherchait un bouton
    # « 🙌 » ; #1034 (ISC-887, b58a5b0b) a RETIRÉ ce bouton figé de tous les
    # écrans au profit de la barre partagée `shared/_boost_bar` — chips + ✕ +
    # composeur. Le relevé le disait littéralement : « expected to find visible
    # button "🙌" … Also found "", "" », c'est-à-dire des boutons présents mais
    # sans cet emoji. Même famille que `boosts_parity` au registre de #1042 : un
    # banc qui recopie en dur une chaîne du produit rougit au premier changement
    # de produit, et son rouge se lit comme une régression.
    #
    # On assert donc la BARRE et son déclencheur, qui sont ce qu'ISC-160 promet.
    assert_selector "[data-testid=boost-bar]"
    assert_selector "[data-testid=boost-button]"

    # ISC-156 — « Get a public link » vit EN LIGNE sur la page du document (le seul
    # form du contrôle quand aucun lien n'existe encore). Placement derrière un menu
    # ••• : absent (note structurelle dans la PR ; consultable sans accès projet =
    # sous-système Public Links, prouvé serveur #27).
    within "[data-testid='public-link-control']" do
      assert_selector "input[type='checkbox']#include_comments", visible: :all
      js_click "input[type='submit']"
      # Le POST est Turbo (asynchrone) : on attend le rendu de l'URL copiable AVANT
      # d'interroger la base (sinon on lit avant la fin de l'écriture — course).
      assert_selector "[data-testid='public-link-url']", wait: ATTENTE_SERVEUR   # URL copiable révélée
    end
    assert doc.reload.public_link&.active?, "un lien public actif est créé"
    screenshot_responsive "docsfiles-07-public-link"
  end

  # ---- ISC-160 : historique de doc (versioning ActionText) -----------------

  test "editing a document keeps a body-version History section on its page (ISC-160 change log)" do
    doc = seed_document("Charte", body: "<div>Version 1</div>", session: true)
    doc.recordable.document_versions.create!(author: @user, body: "<div>Version 0</div>")
    sign_in_as @user
    visit document_path(doc)

    # NB : ceci est le versioning du CORPS de document (ActionText), pas les versions
    # de FICHIER de l'ISC-151 (Replace/See all sur la page fichier), qui n'ont pas d'UI.
    assert_selector "h2", text: /Historique/i, wait: ATTENTE_SERVEUR
    assert_text @user.display_name
    screenshot_responsive "docsfiles-08-doc-history"
  end

  # ---- ISC-150 / 151(fichier) / 157 : contrats serveur (vérifié indirectement)

  test "server contracts live behind unsurfaced UI: 5/10 GB caps, file-version archival, cloud-link recordable (ISC-150/151/157 — indirect)" do
    # ISC-150 — plafond 5 Go autonome ; 10 Go attaché à un document.
    standalone = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
      recordable: Upload.new, title: "libre.bin")
    assert_equal 5.gigabytes, standalone.recordable.max_file_bytes

    parent_doc = seed_document("Porteur")
    attached = Recording.compose!(bucket: @project, creator: @user, parent: parent_doc,
      recordable: Upload.new, title: "joint.bin")
    assert_equal 10.gigabytes, attached.recordable.max_file_bytes

    # ISC-151 (fichier) — le contrat « Replace with a new version » existe et archive.
    up = standalone.recordable
    up.file.attach(io: StringIO.new("v1"), filename: "v1.txt", content_type: "text/plain")
    up.save!
    new_blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("v2"), filename: "v2.txt", content_type: "text/plain")
    assert_difference -> { up.upload_versions.count }, 1 do
      up.replace_with!(new_blob, author: @user)
    end
    assert_equal "v2.txt", up.reload.file.filename.to_s

    # ISC-157 — CloudLink est un recordable, url requise (le formulaire UI, lui, manque).
    cl = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
      recordable: CloudLink.new(url: "https://drive.example/x"), title: "Doc partagé")
    assert_equal "CloudLink", cl.recordable_type
    assert_not CloudLink.new.valid?, "url requise"
  end

  # ---- GAPS STRUCTURELS : routes déclarées, actions/vues jamais câblées -----
  #
  # Preuve en dur (inspection) que des affordances d'écran de l'ISA n'ont PAS d'UI :
  # les routes existent mais ne pointent sur aucune action/vue. À NE PAS confondre
  # avec un bug de régression — c'est l'état réel de la livraison #9. Non corrigé
  # (hors périmètre vérif) ; documenté tel quel dans la PR.

  test "the once-documented structural gaps are now WIRED: folder download and bulk actions (ISC-154/158)" do
    # Ce test ÉPINGLAIT deux gaps de l'audit 2026-07-04. Ils sont comblés depuis
    # (#696, tri « gap comblé — le test s'inverse ») : le zip de dossier par #27/
    # ISC-158 (async, lien de téléchargement au coffre), les actions de masse par
    # #201 puis la barre complète #441. Le test prouve désormais le câblage — il
    # rougira si l'une des deux actions disparaît.

    # ISC-158 — « Télécharger ce dossier » (zip async) : l'action existe.
    assert_includes VaultsController.instance_methods(false), :download,
      "vaults#download (zip de dossier) doit rester câblée"

    # ISC-154 — actions en masse sur multi-sélection : le contrôleur existe et
    # porte son action bulk.
    assert "VaultItemsController".safe_constantize,
      "VaultItemsController (actions de masse) doit exister"
    assert_includes VaultItemsController.instance_methods(false), :bulk
  end
end
