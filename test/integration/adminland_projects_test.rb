require "test_helper"

# #783 — « Projets » de l'Adminland : la vue de GOUVERNANCE qui manquait. Un
# admin voyait bien tous les projets à l'accueil, mais sous forme de grille
# orientée « travail du jour » — ni le mode d'accès, ni les membres. Répondre à
# « qui a accès à quoi ? » demandait d'ouvrir les projets un par un.
#
# Admins du hub uniquement (décision Michael, 2026-08-20). Depuis le 2026-10-07,
# les réglages en un geste s'y basculent aussi, projet par projet.
class AdminlandProjectsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)  # admin de Wallonie
    @member = users(:two) # membre simple de Wallonie
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)

    @open = Project.create!(hub: @hub, name: "Aaa Verger commun", kind: "circle",
                              access: "all_access", creator: @admin)
    @closed = Project.create!(hub: @hub, name: "Bbb Dossier sensible", kind: "circle",
                             access: "invite_only", creator: @member)
    @elsewhere = Project.create!(hub: @other_hub, name: "Zzz Projecte català", kind: "circle",
                                creator: @admin)
    # Une adhésion ne naît pas d'une création : elle se pose (comme partout ailleurs).
    @open.project_memberships.create!(user: @admin)
    @closed.project_memberships.create!(user: @member)

    # Un projet RATTACHÉ À UN PÔLE. La fixture `poles.yml` est vide à dessein
    # (#503) et aucun projet de la base de dév n'a de `pole_id` : la branche
    # `if project.pole` de la vue n'était donc jamais évaluée, ni au banc ni au
    # replay. C'est ce trou qui a laissé partir `pole.name` en prod alors que
    # le modèle porte `label` — 500 sur la page entière dès qu'un projet a un
    # pôle, ce qui est le cas de presque tous en prod.
    # On RATTACHE le pôle à un projet existant plutôt que d'en créer un
    # troisième : les décomptes de la page sont eux-mêmes sous test.
    @pole = Pole.create!(hub: @hub, label: "Pépinière-école", canonical_key: "nursery")
    @closed.update!(pole: @pole)
  end

  def connected(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # La liste est en React : la page v1 y redirige, et c'est l'API qui dit ce que l'écran affiche
  # (mêmes projets, même rangement en trois sections).
  def api_projects
    get "/api/v1/my/hub/settings/projects"
    assert_response :success
    JSON.parse(response.body)["hub_reglages_projets"]
  end

  def ids(section) = section.map { |p| p["id"] }

  test "un admin du hub est redirigé vers l'écran React des projets" do
    connected @admin
    get hub_settings_projects_path
    assert_redirected_to "/app/hub/settings/projects"
  end

  test "un membre non-admin est refoulé, comme partout dans l'Adminland" do
    connected @member
    get hub_settings_projects_path
    assert_redirected_to root_path
    assert_equal I18n.t("flash.tenancy.admins_only"), flash[:alert]
  end

  # Le cœur de l'écran : un projet SUR INVITATION dont l'admin n'est pas membre doit y
  # figurer, sinon la vue de gouvernance ne gouverne rien.
  test "un projet sur invitation dont l'admin n'est PAS membre apparaît quand même" do
    refute @closed.members.exists?(@admin.id), "l'admin n'est pas membre de ce projet"
    connected @admin
    p = api_projects
    assert_equal [ @closed.id ], ids(p["invitation"])
    assert_equal [ @open.id ], ids(p["ouverts"])
  end

  test "aucun projet d'un autre hub n'apparaît" do
    connected @admin
    p = api_projects
    assert_not_includes ids(p["ouverts"]) + ids(p["invitation"]) + ids(p["archives"]), @elsewhere.id
  end

  test "le QG du hub est listé comme les autres projets" do
    qg = Project.create!(hub: @hub, name: "Ccc Quartier général", kind: "hq", creator: @admin)
    connected @admin
    p = api_projects
    assert_includes ids(p["ouverts"]) + ids(p["invitation"]), qg.id
    assert_equal 3, (p["ouverts"] + p["invitation"]).size
    assert qg.hq?
  end

  test "le mode d'accès de chaque projet est celui de sa section, et chaque ligne le dit" do
    connected @admin
    p = api_projects
    assert_equal [ "all_access" ], p["ouverts"].map { |x| x["acces"] }
    assert_equal [ "invite_only" ], p["invitation"].map { |x| x["acces"] }
  end

  # Nova est membre de CHAQUE projet : la compter ferait mentir l'écran sur la taille réelle des équipes.
  test "un compte non humain n'est ni affiché ni compté parmi les membres" do
    nova = User.nova
    @open.project_memberships.find_or_create_by!(user: nova)
    assert @open.members.exists?(nova.id), "Nova est bien membre en base"

    connected @admin
    row = api_projects["ouverts"].find { |x| x["id"] == @open.id }
    assert_equal [ @admin.display_name ], row["membres"].map { |m| m["nom"] }, "seul le créateur humain est compté"
  end

  test "un projet sans membre humain a une liste de membres vide, que l'écran dit « Personne »" do
    empty = Project.create!(hub: @hub, name: "Fff Chantier désert", kind: "circle", creator: @admin)
    connected @admin
    row = (api_projects["ouverts"] + api_projects["invitation"]).find { |x| x["id"] == empty.id }
    assert_equal [], row["membres"]
  end

  test "les modèles n'apparaissent pas ; les archivés vont dans leur section, en bas" do
    template = Project.create!(hub: @hub, name: "Ddd Modèle de formation", kind: "academy",
                             creator: @admin, is_template: true)
    old = Project.create!(hub: @hub, name: "Eee Vieux chantier", kind: "circle",
                           creator: @admin, status: "archived")
    connected @admin
    p = api_projects
    all = ids(p["ouverts"]) + ids(p["invitation"]) + ids(p["archives"])
    assert_not_includes all, template.id
    assert_equal 2, (p["ouverts"] + p["invitation"]).size
    assert_equal [ old.id ], ids(p["archives"])
  end

  # ── 2026-10-28 — trois sections : ouverts, sur invitation, archivés ────────

  test "les projets ouverts à tout le hub sont regroupés en tête, avant ceux sur invitation" do
    connected @admin
    p = api_projects
    assert_equal %w[ouverts invitation archives], p.keys.grep(/\A(ouverts|invitation|archives)\z/)
    assert_equal [ @open.id ], ids(p["ouverts"])
    assert_equal [ @closed.id ], ids(p["invitation"])
  end

  # La confirmation avant d'archiver vit dans l'écran React (`ProjetsModeles.test.tsx`,
  # « archiver se confirme »).
  test "un admin archive un projet depuis la liste, puis le désarchive" do
    connected @admin
    patch hub_settings_archive_project_path(@closed)
    assert_redirected_to hub_settings_projects_path(anchor: "projets-archives")
    assert_equal "archived", @closed.reload.status

    p = api_projects
    assert_equal [ @closed.id ], ids(p["archives"])
    assert_not_includes ids(p["ouverts"]) + ids(p["invitation"]), @closed.id

    patch hub_settings_unarchive_project_path(@closed)
    assert_equal "active", @closed.reload.status
  end

  test "le QG ne propose pas Archiver, et un PATCH forgé est refusé" do
    qg = Project.create!(hub: @hub, name: "Ccc Quartier général", kind: "hq", creator: @admin)
    connected @admin
    row = (api_projects["ouverts"] + api_projects["invitation"]).find { |x| x["id"] == qg.id }
    assert_equal false, row["archivable"]

    patch hub_settings_archive_project_path(qg)
    assert_redirected_to hub_settings_projects_path
    assert_equal "active", qg.reload.status
  end

  test "un membre non-admin n'archive rien, et un projet d'un autre hub est introuvable" do
    connected @member
    patch hub_settings_archive_project_path(@closed)
    assert_redirected_to root_path
    assert_equal "active", @closed.reload.status

    connected @admin
    patch hub_settings_archive_project_path(@elsewhere)
    assert_response :not_found
    assert_equal "active", @elsewhere.reload.status
  end

  test "le nom du projet mène au projet" do
    connected @admin
    row = api_projects["ouverts"].find { |x| x["id"] == @open.id }
    assert_equal "/app/projects/#{@open.id}", row["page"]
  end

  # v2 (C6, partie B) : la carte mène à l'écran React ; la page v1 reste en place.
  test "le tableau de bord de l'Adminland porte une carte vers la page" do
    connected @admin
    get hub_settings_root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=?][href=?]", "hub-settings-projects-link", "/app/hub/settings/projects"
  end
  # Régression du 500 de prod : la lecture doit tenir, et nommer le pôle avec le libellé que
  # le modèle porte réellement (`label`, pas `name`).
  test "un projet rattaché à un pôle affiche le libellé du pôle, et la lecture tient" do
    connected @admin
    row = api_projects["invitation"].find { |x| x["id"] == @closed.id }
    assert_equal "Pépinière-école", row["pole"]
  end

  # ── 2026-10-07 — les réglages de chaque projet, depuis l'admin du hub ───────

  test "un admin bascule la veille de Nova d'un projet dont il n'est pas membre" do
    refute @closed.members.exists?(@admin.id)
    connected @admin
    row = api_projects["invitation"].find { |x| x["id"] == @closed.id }
    assert_equal "/app/projects/#{@closed.id}/settings", row["settings_url"]
    assert_equal false, row["nova_watch"]

    patch hub_settings_project_path(@closed), params: { project: { nova_watch: "true" } }
    assert_redirected_to hub_settings_projects_path(anchor: "projet-#{@closed.id}")
    assert @closed.reload.nova_watch

    patch hub_settings_project_path(@closed), params: { project: { nova_watch: "false" } }
    refute @closed.reload.nova_watch
  end

  test "suivi du temps, mise en avant et accès se basculent d'ici ; le statut, non" do
    connected @admin
    patch hub_settings_project_path(@open),
          params: { project: { time_tracking_enabled: "true", featured: "true", access: "invite_only", status: "archived" } }
    @open.reload
    assert @open.time_tracking_enabled
    assert @open.featured
    assert_equal "invite_only", @open.access
    assert_equal "active", @open.status, "archiver a sa propre porte, confirmée"
  end

  test "un membre non-admin ne bascule rien, et un projet d'un autre hub est introuvable" do
    connected @member
    patch hub_settings_project_path(@closed), params: { project: { nova_watch: "true" } }
    assert_redirected_to root_path
    refute @closed.reload.nova_watch

    connected @admin
    patch hub_settings_project_path(@elsewhere), params: { project: { nova_watch: "true" } }
    assert_response :not_found
    refute @elsewhere.reload.nova_watch
  end
end
