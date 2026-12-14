require "test_helper"

# ISC-154 — les actions de masse du coffre. La barre ne débouchait que sur la
# corbeille ; elle porte maintenant déplacer / copier / renommer / couleur /
# télécharger / archiver / corbeille.
#
# La probe la plus importante du lot est celle d'ISOLATION : un identifiant forgé
# dans la requête ne doit jamais rejoindre le lot, quel que soit le geste.
class VaultBulkActionsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  # ── Isolation : le test que l'issue nomme comme le plus important ───────────

  test "un identifiant d'un autre hub est ignoré par CHAQUE action de masse" do
    mine = document!("Le mien")
    foreign = foreign_document!

    VaultItemsController::BULK_ACTIONS.each do |action|
      post bulk_vault_items_path,
           params: { vault_id: @vault.id, bulk_action: action, ids: [ foreign.id, mine.id ],
                     title: "Renommé", color: "blue", target_folder_id: "" }
      assert_response :redirect

      foreign.reload
      assert_equal "active", foreign.status, "#{action} a touché un élément d'un autre hub"
      assert_equal "Étranger", foreign.title, "#{action} a renommé un élément d'un autre hub"
    end
  end

  test "un élément d'un AUTRE coffre du même projet ne rejoint pas le lot" do
    other_vault = @project.install_tool!(kind: "vault", name: "Autre coffre", creator: @user).root_recording
    outsider = Recording.compose!(bucket: @project, creator: @user, parent: other_vault,
                                  recordable: Document.new, title: "Ailleurs")

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "trash", ids: [ outsider.id ] }
    assert_equal "active", outsider.reload.status
  end

  # ── Un test par geste ------------------------------------------------------

  test "déplacer une sélection dans un dossier" do
    folder = folder!("Archives 2025")
    a, b = document!("A"), document!("B")

    post bulk_vault_items_path,
         params: { vault_id: @vault.id, bulk_action: "move", ids: [ a.id, b.id ], target_folder_id: folder.id }
    assert_redirected_to vault_path(@vault)

    assert_equal folder, a.reload.parent
    assert_equal folder, b.reload.parent
  end

  test "un dossier ne se déplace pas dans lui-même" do
    folder = folder!("Archives")

    post bulk_vault_items_path,
         params: { vault_id: @vault.id, bulk_action: "move", ids: [ folder.id ], target_folder_id: folder.id }
    assert_equal @vault, folder.reload.parent, "le détacher de l'arbre le rendrait inatteignable"
  end

  test "copier une sélection dans un dossier, en réutilisant la duplication unitaire" do
    folder = folder!("Modèles")
    source = document!("Charte", body: "<div>Les règles</div>")

    assert_difference -> { Recording.where(recordable_type: "Document").count }, 1 do
      post bulk_vault_items_path,
           params: { vault_id: @vault.id, bulk_action: "copy", ids: [ source.id ], target_folder_id: folder.id }
    end

    copy = folder.children.reload.first
    assert_equal "Charte", copy.title
    assert_match "Les règles", copy.recordable.body.to_s
    assert_equal "active", source.reload.status, "copier ne déplace pas l'original"
  end

  test "renommer n'agit que sur une sélection unique" do
    a, b = document!("A"), document!("B")

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "rename", ids: [ a.id, b.id ], title: "Nouveau" }
    assert_equal "A", a.reload.title, "trois homonymes ne se démêlent plus ensuite"
    assert_equal "B", b.reload.title

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "rename", ids: [ a.id ], title: "Nouveau" }
    assert_equal "Nouveau", a.reload.title
  end

  test "la palette pose une couleur sur les dossiers, et sait la retirer" do
    folder = folder!("Photos")
    document = document!("Charte")

    post bulk_vault_items_path,
         params: { vault_id: @vault.id, bulk_action: "color", ids: [ folder.id, document.id ], color: "blue" }
    assert_equal "blue", folder.reload.recordable.color
    assert_equal "active", document.reload.status, "un document dans le lot est simplement ignoré"

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "color", ids: [ folder.id ], color: "" }
    assert_nil folder.reload.recordable.color, "la pastille barrée retire la couleur"
  end

  test "une couleur inconnue ne passe pas" do
    folder = folder!("Photos")
    folder.recordable.update!(color: "blue")

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "color", ids: [ folder.id ], color: "chartreuse" }
    assert_equal "blue", folder.reload.recordable.color
  end

  test "télécharger enfile l'archive du coffre restreinte à la sélection" do
    a = document!("A")
    document!("B")

    assert_enqueued_with(job: VaultZipJob, args: [ { vault_recording_id: @vault.id, user_id: @user.id, only_ids: [ a.id ] } ]) do
      post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "download", ids: [ a.id ] }
    end
  end

  test "archiver une sélection emmène le contenu des dossiers (ISC-363)" do
    folder = folder!("Archives")
    inside = Recording.compose!(bucket: @project, creator: @user, parent: folder,
                                recordable: Document.new, title: "Dedans")

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "archive", ids: [ folder.id ] }
    assert_equal "archived", folder.reload.status
    assert_equal "archived", inside.reload.status, "le geste unitaire le fait ; le lot ne doit pas l'oublier"
  end

  # ── Non-régression ---------------------------------------------------------

  test "la corbeille groupée ne régresse pas" do
    a, b = document!("A"), document!("B")

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "trash", ids: [ a.id, b.id ] }
    assert_redirected_to vault_path(@vault)
    assert_equal "trashed", a.reload.status
    assert_equal "trashed", b.reload.status
  end

  test "une action inconnue ou une sélection vide ne fait rien et le dit" do
    a = document!("A")

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "incinerer", ids: [ a.id ] }
    assert_equal "active", a.reload.status

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "trash", ids: [] }
    assert_equal "active", a.reload.status
  end

  test "la barre de sélection expose tous les gestes" do
    folder!("Archives")
    document!("A")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    %w[move copy rename download archive trash].each do |action|
      assert_select "[data-testid='vault-bulk-#{action}']", 1, "le geste #{action} doit être offert"
    end
    assert_select "[data-testid='vault-bulk-color']", Vault::COLORS.size
    # Une pastille est VIDE : `button_tag` nourri d'un seul hash rend le hash
    # comme contenu (soupe d'attributs à l'écran, prise par la capture mobile
    # du 2026-08-04) — le testid, lui, restait vert. On épingle le texte.
    assert_select "[data-testid='vault-bulk-color']", text: "", count: Vault::COLORS.size
    assert_select "[data-testid='vault-bulk-color-none']", 1
    assert_select "[data-testid='vault-bulk-target']", 1
  end

  # ── #1177 — le glisser-pour-ranger passe par CE chemin d'écriture ──────────
  #
  # Aucun endpoint neuf : « déposer sur un dossier » et « Remonter dans … » sont
  # le même `bulk_action=move` avec un lot d'un seul élément. Ce qui change ici,
  # c'est la DESTINATION acceptée (le parent direct) et le refus des cycles.

  test "le parent direct du coffre courant est une destination acceptée" do
    dossier = folder!("Archives")
    dedans = Recording.compose!(bucket: @project, creator: @user, parent: dossier,
                                recordable: Document.new, title: "Devis")

    # On est DANS le sous-dossier ; la cible « Remonter dans Docs & Files » nomme
    # son parent, qui n'est pas un de ses enfants — la seule voie que le
    # `select` de la barre de sélection connaissait.
    post bulk_vault_items_path,
         params: { vault_id: dossier.id, bulk_action: "move", ids: [ dedans.id ], target_folder_id: @vault.id }
    assert_redirected_to vault_path(dossier)

    assert_equal @vault, dedans.reload.parent
  end

  test "un dossier d'un AUTRE coffre ne devient jamais la destination" do
    dossier = folder!("Archives")
    ailleurs = @project.install_tool!(kind: "vault", name: "Autre coffre", creator: @user).root_recording
    document = document!("Charte")

    post bulk_vault_items_path,
         params: { vault_id: @vault.id, bulk_action: "move", ids: [ document.id ], target_folder_id: ailleurs.id }

    assert_equal @vault, document.reload.parent, "la destination retombe sur le coffre courant"
    assert_equal 0, ailleurs.children.count
    assert_equal 0, dossier.children.count
  end

  test "un dossier d'un AUTRE hub ne devient jamais la destination" do
    etranger = foreign_document!.parent # la racine du coffre de l'autre hub
    document = document!("Charte")

    post bulk_vault_items_path,
         params: { vault_id: @vault.id, bulk_action: "move", ids: [ document.id ], target_folder_id: etranger.id }

    assert_equal @vault, document.reload.parent
  end

  # ISC-1110 — LES CYCLES, prouvés par des requêtes FORGÉES et non par l'écran
  # qui n'offre pas la cible : masquer une destination n'est pas une frontière.
  #
  # Deux couches, et il faut les deux. (1) Ici, la double relecture scopée rend
  # le cycle inatteignable par construction : la sélection ET la destination
  # sortent du MÊME `vault.children`, donc un descendant profond ne se nomme
  # même pas — la destination retombe silencieusement sur le coffre courant.
  # (2) La règle elle-même vit sur la spine (`recording_parent_cycle_test`),
  # parce que `bulk` n'est pas le seul chemin qui écrit un parent.
  test "une requête forgée vers un descendant profond ne trouve pas sa destination" do
    a = folder!("A")
    b = Recording.compose!(bucket: @project, creator: @user, parent: a, recordable: Vault.new, title: "A/B")
    c = Recording.compose!(bucket: @project, creator: @user, parent: b, recordable: Vault.new, title: "A/B/C")

    [ b, c ].each do |cible|
      post bulk_vault_items_path,
           params: { vault_id: @vault.id, bulk_action: "move", ids: [ a.id ], target_folder_id: cible.id }
      assert_equal @vault, a.reload.parent, "A ne doit pas descendre sous #{cible.title}"
    end

    # L'arbre est entier : chaque dossier se rejoint toujours depuis la racine.
    assert_equal [ @vault, a, b ], [ a.reload.parent, b.reload.parent, c.reload.parent ]
  end

  test "un dossier coloré montre sa couleur dans la liste" do
    folder = folder!("Photos")
    folder.recordable.update!(color: "green")

    get vault_path(@vault, ancienne: 1)
    assert_select "[data-testid='vault-folder-color']", 1
  end

  private
    def document!(title, body: "<div>corps</div>")
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Document.new, title: title)
      recording.recordable.update!(body: body)
      recording
    end

    def folder!(title)
      Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                         recordable: Vault.new, title: title)
    end

    def foreign_document!
      other_hub = hubs(:catalunya)
      project = Project.create!(hub: other_hub, name: "Cercle CA", kind: "circle", creator: @user)
      project.project_memberships.create!(user: @user)
      vault = project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
      Recording.compose!(bucket: project, creator: @user, parent: vault,
                         recordable: Document.new, title: "Étranger")
    end
end
