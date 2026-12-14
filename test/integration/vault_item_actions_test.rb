require "test_helper"

# #816 — deux manques jumeaux du coffre.
#
# (1) Un fichier téléversé était FIGÉ : ni son nom (celui du fichier d'origine,
# souvent « IMG_4821.jpg »), ni sa légende, ni la moindre note ne pouvaient
# bouger après coup. Un plan cadastral qui s'appelle « scan0007.pdf » dans le
# coffre du projet, personne ne le retrouve.
#
# (2) Le ••• d'une ligne du coffre n'offrait que QUATRE gestes là où Basecamp en
# porte huit : pour archiver un fichier, il fallait le sélectionner à la case,
# viser la barre d'actions, et n'archiver que lui.
class VaultItemActionsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @projet.project_memberships.find_or_create_by!(user: @user)
    @vault = @projet.install_tool!(kind: "vault", creator: @user).root_recording
    @upload = Recording.compose!(bucket: @projet, creator: @user, parent: @vault,
                                 recordable: Upload.new(caption: "Scan brut"), title: "scan0007.pdf")
    @upload.recordable.file.attach(io: StringIO.new("des octets"), filename: "scan0007.pdf", content_type: "application/pdf")
  end

  # ── Renommer + notes ────────────────────────────────────────────────────────
  test "renommer un fichier et écrire ses notes" do
    patch upload_path(@upload), params: { upload: { title: "Plan cadastral 2027",
                                                    caption: "Reçu du géomètre",
                                                    notes: "<div>Feuille 3 uniquement. Le nord est à droite.</div>" } }
    assert_redirected_to upload_path(@upload)

    @upload.reload
    assert_equal "Plan cadastral 2027", @upload.title
    assert_equal "Reçu du géomètre", @upload.recordable.caption
    assert_match(/Feuille 3 uniquement/, @upload.recordable.notes.to_s)
  end

  test "un nom vidé ne remplace pas le nom existant" do
    patch upload_path(@upload), params: { upload: { title: "  " } }
    assert_equal "scan0007.pdf", @upload.reload.title, "on ne se retrouve pas avec un fichier sans nom"
  end

  test "le renommage laisse une trace dans le fil d'activité" do
    assert_difference -> { Event.where(target: @upload, action: "updated").count }, 1 do
      patch upload_path(@upload), params: { upload: { title: "Plan cadastral 2027" } }
    end
  end

  test "la page du fichier porte le formulaire d'édition, en place" do
    get upload_path(@upload, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=upload-edit-form]", 1
    assert_equal "scan0007.pdf", css_select("[data-testid=upload-title-field]").sole["value"]
    assert_equal "Scan brut", css_select("[data-testid=upload-caption-field]").sole["value"]
  end

  test "les notes s'affichent sur la page du fichier" do
    @upload.recordable.update!(notes: "<div>Feuille 3 uniquement.</div>")

    get upload_path(@upload, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=upload-notes]"
    assert_match(/Feuille 3 uniquement/, response.body)
  end

  test "un non-membre d'un projet invite_only ne peut pas renommer" do
    @projet.update!(access: "invite_only")
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    sign_in_as autre
    post switch_hub_path(@hub)

    # #1170 — le refus vient du MODÈLE (`Project::ReadOnlyAccess`) et sort en 403 :
    # un 404 mentirait sur un fichier qu'on vient de voir à l'écran.
    patch upload_path(@upload), params: { upload: { title: "Détourné" } }
    assert_response :forbidden
    assert_equal "scan0007.pdf", @upload.reload.title
  end

  # ── Le ••• de ligne, complet ────────────────────────────────────────────────
  test "le ••• d'une ligne porte les gestes de la spine, pas seulement quatre" do
    # Un SECOND projet, sinon « Déplacer » et « Copier » n'ont nulle part où
    # aller et le partiel les masque — à raison.
    autre = Project.create!(hub: @hub, name: "Cursus 2027", kind: "circle", creator: @user, access: "all_access")
    autre.project_memberships.find_or_create_by!(user: @user)
    # Un DOCUMENT en plus : « Copier » n'est offert qu'aux types duplicables
    # (`Recording::COPYABLE_TYPES` — Message, Document, Card), pas à un fichier.
    Recording.compose!(bucket: @projet, creator: @user, parent: @vault,
                       recordable: Document.new, title: "Compte-rendu")

    get vault_path(@vault, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=item-open]"
    assert_select "[data-testid=item-download]"
    # Ceux qui n'existaient QUE par la multi-sélection ou la page de l'élément.
    assert_select "[data-testid=spine-archive]", minimum: 1
    assert_select "[data-testid=spine-move]", minimum: 1
    assert_select "[data-testid=spine-copy]", minimum: 1
    assert_select "[data-testid=copy-link]", minimum: 1
    assert_select "[data-testid=send-to-someone]", minimum: 1
    assert_select "[data-testid=spine-trash]", minimum: 1
  end

  # La couleur n'existe QUE sur les dossiers (`Vault#color`) : la palette ne doit
  # apparaître que là où elle veut dire quelque chose.
  test "la palette n'apparaît que sur les dossiers" do
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=item-colors]", 0, "un fichier n'a pas de couleur"

    Recording.compose!(bucket: @projet, creator: @user, parent: @vault,
                       recordable: Vault.new, title: "Chantier 2027")
    get vault_path(@vault, ancienne: 1)
    assert_select "[data-testid=item-colors]", 1
  end

  test "archiver depuis le ••• d'une ligne archive l'élément" do
    patch archive_recording_path(@upload)
    assert_equal "archived", @upload.reload.status
  end

  # Le critère « pas de logique dupliquée » : la couleur unitaire emprunte le
  # MÊME endpoint que la barre de sélection, avec un lot d'un seul élément.
  test "la couleur d'un dossier passe par le chemin des gestes groupés" do
    dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @vault,
                                 recordable: Vault.new, title: "Chantier 2027")

    post bulk_vault_items_path(vault_id: @vault.id),
         params: { ids: [ dossier.id ], bulk_action: "color", color: "green" }
    assert_redirected_to vault_path(@vault)
    assert_equal "green", dossier.reload.recordable.color

    post bulk_vault_items_path(vault_id: @vault.id),
         params: { ids: [ dossier.id ], bulk_action: "color", color: "" }
    assert_nil dossier.reload.recordable.color, "la pastille barrée retire la couleur"
  end

  test "le formulaire de couleur d'une ligne vise bien le chemin groupé" do
    dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @vault,
                                 recordable: Vault.new, title: "Chantier 2027")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    formulaire = css_select("[data-testid=item-colors] form").first
    assert_equal bulk_vault_items_path(vault_id: @vault.id), formulaire["action"]
    assert_equal dossier.id.to_s, formulaire.css("input[name='ids[]']").first["value"]
    assert_equal "color", formulaire.css("input[name=bulk_action]").first["value"]
  end

  test "la corbeille de ligne garde sa confirmation" do
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    formulaire = css_select("[data-testid=spine-trash]").first&.ancestors("form")&.first
    assert formulaire, "le geste de corbeille est là"
    assert formulaire["data-turbo-confirm"].present?, "et il confirme (règle Michael 2026-08-05)"
  end
end
