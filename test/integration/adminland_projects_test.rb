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
    @autre_hub = hubs(:catalunya)

    @ouvert = Project.create!(hub: @hub, name: "Aaa Verger commun", kind: "circle",
                              access: "all_access", creator: @admin)
    @ferme = Project.create!(hub: @hub, name: "Bbb Dossier sensible", kind: "circle",
                             access: "invite_only", creator: @member)
    @ailleurs = Project.create!(hub: @autre_hub, name: "Zzz Projecte català", kind: "circle",
                                creator: @admin)
    # Une adhésion ne naît pas d'une création : elle se pose (comme partout ailleurs).
    @ouvert.project_memberships.create!(user: @admin)
    @ferme.project_memberships.create!(user: @member)

    # Un projet RATTACHÉ À UN PÔLE. La fixture `poles.yml` est vide à dessein
    # (#503) et aucun projet de la base de dév n'a de `pole_id` : la branche
    # `if project.pole` de la vue n'était donc jamais évaluée, ni au banc ni au
    # replay. C'est ce trou qui a laissé partir `pole.name` en prod alors que
    # le modèle porte `label` — 500 sur la page entière dès qu'un projet a un
    # pôle, ce qui est le cas de presque tous en prod.
    # On RATTACHE le pôle à un projet existant plutôt que d'en créer un
    # troisième : les décomptes de la page sont eux-mêmes sous test.
    @pole = Pole.create!(hub: @hub, label: "Pépinière-école", canonical_key: "nursery")
    @ferme.update!(pole: @pole)
  end

  def connecte(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  test "un admin du hub ouvre la page" do
    connecte @admin
    get hub_settings_projects_path
    assert_response :success
    assert_select "[data-testid=?]", "adminland-projects"
  end

  test "un membre non-admin est refoulé, comme partout dans l'Adminland" do
    connecte @member
    get hub_settings_projects_path
    assert_redirected_to root_path
    assert_equal I18n.t("flash.tenancy.admins_only"), flash[:alert]
  end

  # Le cœur de la page : un projet SUR INVITATION dont l'admin n'est pas membre
  # doit y figurer — sinon la vue de gouvernance ne gouverne rien.
  test "un projet sur invitation dont l'admin n'est PAS membre apparaît quand même" do
    refute @ferme.members.exists?(@admin.id), "l'admin n'est pas membre de ce projet"
    connecte @admin
    get hub_settings_projects_path
    assert_select "[data-testid=?]", "adminland-project-row", 2
    assert_match(/Bbb Dossier sensible/, response.body)
  end

  test "aucun projet d'un autre hub n'apparaît" do
    connecte @admin
    get hub_settings_projects_path
    assert_no_match(/Projecte català/, response.body)
  end

  test "le QG du hub est listé comme les autres projets" do
    qg = Project.create!(hub: @hub, name: "Ccc Quartier général", kind: "hq", creator: @admin)
    connecte @admin
    get hub_settings_projects_path
    assert_match(/Quartier général/, response.body)
    assert_select "[data-testid=?]", "adminland-project-row", 3
    assert qg.hq?
  end

  test "le badge d'accès dit le mode réel de chaque projet" do
    connecte @admin
    get hub_settings_projects_path
    badges = css_select("[data-testid=adminland-project-access]").map { |b| b.text.strip }
    # Tri par nom : « Aaa » (ouvert) avant « Bbb » (sur invitation).
    assert_equal [ I18n.t("ui.adminland_projets_acces_ouvert"),
                   I18n.t("ui.adminland_projets_acces_invitation") ], badges
  end

  # Nova est membre de CHAQUE projet : l'afficher et la compter ferait mentir
  # la page sur la taille réelle des équipes.
  test "un compte non humain n'est ni affiché ni compté parmi les membres" do
    nova = User.nova
    @ouvert.project_memberships.find_or_create_by!(user: nova)
    assert @ouvert.members.exists?(nova.id), "Nova est bien membre en base"

    connecte @admin
    get hub_settings_projects_path
    ligne = css_select("[data-testid=adminland-project-row]").first.to_s
    # Les pastilles de membres seulement : le réglage « Veille de Nova » de la
    # même ligne la nomme, à juste titre.
    membres = css_select("[data-testid=adminland-project-row]").first.css("[data-testid=adminland-project-member]").text
    assert_no_match(/#{Regexp.escape(nova.display_name)}/, membres)
    assert_match(/1 membre/, ligne, "seul le créateur humain est compté")
  end

  test "un projet sans membre humain le dit, plutôt que de laisser un vide muet" do
    Project.create!(hub: @hub, name: "Fff Chantier désert", kind: "circle", creator: @admin)
    connecte @admin
    get hub_settings_projects_path
    assert_match(/#{Regexp.escape(I18n.t("ui.adminland_projets_personne"))}/, response.body)
  end

  test "les modèles n'apparaissent pas ; les archivés vont dans leur section, en bas" do
    Project.create!(hub: @hub, name: "Ddd Modèle de formation", kind: "academy",
                    creator: @admin, is_template: true)
    Project.create!(hub: @hub, name: "Eee Vieux chantier", kind: "circle",
                    creator: @admin, status: "archived")
    connecte @admin
    get hub_settings_projects_path
    assert_no_match(/Modèle de formation/, response.body)
    assert_select "[data-testid=?]", "adminland-project-row", 2
    assert_select "[data-testid=adminland-section-archives] [data-testid=adminland-archived-project-row]", 1
    assert_select "[data-testid=adminland-section-archives]", text: /Vieux chantier/
  end

  # ── 2026-10-28 — trois sections : ouverts, sur invitation, archivés ────────

  test "les projets ouverts à tout le hub sont regroupés en tête, avant ceux sur invitation" do
    connecte @admin
    get hub_settings_projects_path
    assert_select "[data-testid=adminland-section-ouverts] [data-testid=adminland-project-row][data-project-id=?]", @ouvert.id.to_s
    assert_select "[data-testid=adminland-section-ouverts] [data-testid=adminland-project-row]", 1
    assert_select "[data-testid=adminland-section-invitation] [data-testid=adminland-project-row][data-project-id=?]", @ferme.id.to_s
    ordre = css_select("section[data-testid]").map { |n| n["data-testid"] }
    assert_equal %w[adminland-section-ouverts adminland-section-invitation adminland-section-archives], ordre
  end

  test "un admin archive un projet depuis la liste, avec confirmation, puis le désarchive" do
    connecte @admin
    get hub_settings_projects_path
    assert_select "form[action=?][data-turbo-confirm]", hub_settings_archive_project_path(@ferme)

    patch hub_settings_archive_project_path(@ferme)
    assert_redirected_to hub_settings_projects_path(anchor: "projets-archives")
    assert_equal "archived", @ferme.reload.status

    get hub_settings_projects_path
    assert_select "[data-testid=adminland-archived-project-row][data-project-id=?]", @ferme.id.to_s
    assert_select "[data-testid=adminland-project-row][data-project-id=?]", @ferme.id.to_s, 0

    patch hub_settings_unarchive_project_path(@ferme)
    assert_equal "active", @ferme.reload.status
  end

  test "le QG ne propose pas Archiver, et un PATCH forgé est refusé" do
    qg = Project.create!(hub: @hub, name: "Ccc Quartier général", kind: "hq", creator: @admin)
    connecte @admin
    get hub_settings_projects_path
    assert_select "form[action=?]", hub_settings_archive_project_path(qg), 0

    patch hub_settings_archive_project_path(qg)
    assert_redirected_to hub_settings_projects_path
    assert_equal "active", qg.reload.status
  end

  test "un membre non-admin n'archive rien, et un projet d'un autre hub est introuvable" do
    connecte @member
    patch hub_settings_archive_project_path(@ferme)
    assert_redirected_to root_path
    assert_equal "active", @ferme.reload.status

    connecte @admin
    patch hub_settings_archive_project_path(@ailleurs)
    assert_response :not_found
    assert_equal "active", @ailleurs.reload.status
  end

  test "le nom du projet mène au projet" do
    connecte @admin
    get hub_settings_projects_path
    assert_select "a[href=?]", project_path(@ouvert)
  end

  test "le total est annoncé en tête de page" do
    connecte @admin
    get hub_settings_projects_path
    assert_match(/#{Regexp.escape(I18n.t("ui.adminland_projets_compte", count: 2))}/, response.body)
  end

  # v2 (C6, partie B) : la carte mène à l'écran React ; la page v1 reste en place.
  test "le tableau de bord de l'Adminland porte une carte vers la page" do
    connecte @admin
    get hub_settings_root_path
    assert_response :success
    assert_select "[data-testid=?][href=?]", "hub-settings-projects-link", "/app/hub/reglages/projets"
  end
  # Régression du 500 de prod : la page doit RENDRE, et nommer le pôle avec le
  # libellé que le modèle porte réellement.
  test "un projet rattaché à un pôle affiche le libellé du pôle, et la page tient" do
    connecte @admin
    get hub_settings_projects_path
    assert_response :success
    assert_select "[data-testid=?]", "adminland-projects"
    assert_match "Pépinière-école", response.body
  end
  # ── 2026-10-07 — les réglages de chaque projet, depuis l'admin du hub ───────

  test "un admin bascule la veille de Nova d'un projet dont il n'est pas membre" do
    refute @ferme.members.exists?(@admin.id)
    connecte @admin
    get hub_settings_projects_path
    assert_select "[data-testid=adminland-toggle-nova_watch]", 2
    assert_select "a[data-testid=adminland-project-edit][href=?]", edit_project_path(@ferme)

    patch hub_settings_project_path(@ferme), params: { project: { nova_watch: "true" } }
    assert_redirected_to hub_settings_projects_path(anchor: "projet-#{@ferme.id}")
    assert @ferme.reload.nova_watch

    patch hub_settings_project_path(@ferme), params: { project: { nova_watch: "false" } }
    refute @ferme.reload.nova_watch
  end

  test "suivi du temps, mise en avant et accès se basculent d'ici ; le statut, non" do
    connecte @admin
    patch hub_settings_project_path(@ouvert),
          params: { project: { time_tracking_enabled: "true", featured: "true", access: "invite_only", status: "archived" } }
    @ouvert.reload
    assert @ouvert.time_tracking_enabled
    assert @ouvert.featured
    assert_equal "invite_only", @ouvert.access
    assert_equal "active", @ouvert.status, "archiver a sa propre porte, confirmée"
  end

  test "un membre non-admin ne bascule rien, et un projet d'un autre hub est introuvable" do
    connecte @member
    patch hub_settings_project_path(@ferme), params: { project: { nova_watch: "true" } }
    assert_redirected_to root_path
    refute @ferme.reload.nova_watch

    connecte @admin
    patch hub_settings_project_path(@ailleurs), params: { project: { nova_watch: "true" } }
    assert_response :not_found
    refute @ailleurs.reload.nova_watch
  end
end
