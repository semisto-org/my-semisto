require "test_helper"

# #1031 — LE NETTOYAGE DES ÉCRANS DE TOUS LES JOURS (relevés Michael du
# 2026-09-02). Sept retraits ou déplacements, aucune fonction changée : la
# carte de projet ne lit plus le descriptif, la page projet perd son intertitre
# « Outils », la porte d'ajout d'outil quitte la grille, l'accueil rend sa
# colonne d'activité, la barre du projet dit l'accès au lieu de « Qui
# participe », les tuiles perdent leur carré d'icône, et un dossier qui ne mène
# nulle part ne s'affiche plus.
#
# Ce banc garde la MOITIÉ DIFFICILE de chacun : ce qui doit RESTER. Retirer un
# affichage est facile ; la faute qu'on paie six mois plus tard est d'avoir
# retiré la donnée avec lui.
class NettoyageEcrans1031Test < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @dossier = @hub.folders.create!(name: "Chantiers 2026")
    @project = @hub.projects.create!(name: "Jardin-forêt école", kind: "design",
                                     creator: @user, folder: @dossier)
    @project.project_memberships.create!(user: @user)
    @project.update!(description: "Conception du jardin-forêt pédagogique de Yvoir.")
  end

  # ── ISC-878 — la carte ne rend plus le descriptif ─────────────────────────

  test "ISC-878 : la carte de projet ne rend plus le descriptif, sur l'accueil ET dans un dossier" do
    extrait = "Conception du jardin-forêt pédagogique"

    get root_path
    assert_response :success
    assert_select "[data-testid=project-card-#{@project.id}]", 1, "la carte est bien rendue sur l'accueil"
    assert_no_match extrait, carte_html(response.body, @project),
      "le descriptif a quitté la carte de l'accueil"

    # Sur la page d'un dossier, la carte se rend SANS le local `filing:` (elle ne
    # s'y glisse pas), donc sans son `data-testid` : on la retrouve par son lien.
    get folder_path(@dossier)
    assert_response :success
    carte = Nokogiri::HTML(response.body).at_css("a[href='#{project_path(@project)}']")
    assert carte, "la même carte est rendue dans le dossier"
    assert_no_match extrait, carte.to_html,
      "le descriptif a quitté la carte de la page dossier"
  end

  test "ISC-878 : le descriptif n'est ni supprimé, ni vidé, ni rendu inaccessible" do
    extrait = "Conception du jardin-forêt pédagogique"

    # 1. Il vit toujours en base.
    assert @project.reload.description.present?, "la donnée est intacte"

    # 2. La page du projet le rend.
    get project_path(@project)
    assert_response :success
    assert_match extrait, response.body, "la page du projet porte toujours son descriptif"

    # 3. L'écran d'édition le sert.
    get edit_project_path(@project)
    assert_response :success
    assert_match extrait, response.body, "l'écran « Nom et description » le sert toujours"

    # 4. Et l'API le renvoie — « ne plus l'afficher là » n'est pas « ne plus l'avoir ».
    jeton = ApiToken.create!(user: @user, hub: @hub, name: "banc 1031", scopes: [ "projecto" ])
    get api_v1_project_path(@project), headers: { "Authorization" => "Bearer #{jeton.raw_token}" },
                                       as: :json
    assert_response :success
    assert_match extrait, response.body, "l'API rend toujours le descriptif"
  end

  # ── ISC-879 — le titre « Outils » ─────────────────────────────────────────

  # 2026-10-28 — la grille est partie à son tour : les outils sont des
  # onglets. Le titre « Outils » ne revient pas avec eux.
  test "ISC-879 : la page projet ne titre plus « Outils »" do
    %w[message_board schedule card_table].each { |k| @project.install_tool!(kind: k, creator: @user) }

    get project_path(@project)
    assert_response :success
    doc = Nokogiri::HTML(response.body)

    assert_empty doc.css("h2").select { |h| h.text.strip.casecmp?("Outils") },
      "l'intertitre qui nomme l'évidence est parti"
  end

  test "ISC-879 : la clé i18n `ui.outils` est partie parce que plus rien ne la lit" do
    assert_nil I18n.t("ui.outils", default: nil),
      "la clé part avec le titre — et seulement parce qu'aucune autre surface ne la lisait"
  end

  # ── ISC-883 — l'accueil rend sa colonne d'activité ────────────────────────

  test "ISC-883 : l'accueil ne rend plus le fil du compte, et garde le reste" do
    evenement_recent!

    get root_path
    assert_response :success

    assert_select "[data-testid=home-activity]", 0, "le fil du compte a quitté l'accueil"
    assert_empty Nokogiri::HTML(response.body).css("aside").select { |a| a["class"].to_s.include?("330px") },
      "et avec lui la colonne de 330 px qui le portait"
    assert_select "[data-testid=home-active-people]", 1,
      "les personnes actives des dernières 24 h restent, recomposées en rangée"
    assert_select "[data-testid=home-folders]", 1, "les dossiers restent"
    assert_select "[data-testid=project-card-#{@project.id}]", 1, "les projets restent"
    # On atteint le fil par le lien « Activité » de l'en-tête.
    assert_select "[data-testid=home-quick-nav] a[href='#{activity_path}']", 1
  end

  test "ISC-883 : `shared/_activity_feed` n'est PAS supprimé — la page d'un dossier le rend" do
    evenement_recent!

    get folder_path(@dossier)
    assert_response :success
    assert_select "[data-testid=folder-activity]", 1,
      "le partial partagé vit toujours : la page d'un dossier et la fiche de conception l'utilisent"
  end

  # ── ISC-905 — la barre du projet dit l'accès ──────────────────────────────

  test "ISC-905 : un seul lien porte les avatars ET le mode d'accès" do
    get project_path(@project)
    assert_response :success
    doc = Nokogiri::HTML(response.body)

    lien = doc.at_css("[data-testid=pt-project-people]")
    assert lien, "le lien vers « Qui participe à ce projet ? » est là"
    assert_equal project_people_path(@project), lien["href"], "la destination ne change pas"

    assert lien.at_css("[data-testid=pt-member-avatar]"), "les avatars sont DANS le lien"
    badge = lien.at_css("[data-testid=pt-project-access]")
    assert badge, "le mode d'accès est DANS le même lien — un bloc, un survol"
    assert_equal @project.access, badge["data-state"]

    assert_no_match(/Qui participe(?!\s+à ce projet)/, doc.at_css("[data-testid=perma-toolbar]")&.text.to_s,
                    "« Qui participe » a quitté la barre")
  end

  test "ISC-905 : le libellé suit le mode d'accès et change avec lui" do
    @project.update!(access: "invite_only")
    get project_path(@project)
    assert_select "[data-testid=pt-project-access][data-state=invite_only]", 1
    assert_match I18n.t("ui.pt_access_invite_only"), response.body

    @project.update!(access: "all_access")
    get project_path(@project)
    assert_select "[data-testid=pt-project-access][data-state=all_access]", 1
    assert_match I18n.t("ui.pt_access_all"), response.body
  end

  test "ISC-905 : le QG, dont l'accès ne se change pas, reste correct" do
    qg = @hub.hq_project || @hub.ensure_hq!(@user)

    get project_path(qg)
    assert_response :success
    assert_select "[data-testid=pt-project-access]", 1, "le QG dit son accès comme les autres"
  end

  test "ISC-905 : l'écran d'arrivée garde son titre — c'est la barre qui se raccourcit" do
    get project_people_path(@project)
    assert_response :success
    assert_select "h1", text: /Qui participe/
  end

  test "ISC-905 : la clé `ui.pt_invite_people` est partie parce que plus rien ne la lit" do
    assert_nil I18n.t("ui.pt_invite_people", default: nil)
  end

  # ── ISC-909 — les dossiers vides de droits ────────────────────────────────

  test "ISC-909 : la liste des dossiers diffère selon qui regarde" do
    prive = @hub.folders.create!(name: "Dossier réservé")
    secret = @hub.projects.create!(name: "Chantier confidentiel", kind: "design",
                                   creator: @user, folder: prive, access: "invite_only")
    secret.project_memberships.create!(user: @user)

    # Michael (membre du projet sur invitation) voit les deux dossiers.
    get root_path
    assert_select "[data-testid=folder-card-#{@dossier.id}]", 1
    assert_select "[data-testid=folder-card-#{prive.id}]", 1

    # Une autre personne du hub, non membre du projet sur invitation et non
    # admin, ne voit ni le projet ni le dossier qui ne contient que lui.
    autre = users(:two)
    autre_membership = @hub.memberships.find_by(user: autre) || @hub.memberships.create!(user: autre, role: "member")
    autre_membership.update_column(:role, "member")
    delete session_path rescue nil
    sign_in_as autre
    post switch_hub_path(@hub)

    get root_path
    assert_response :success
    assert_select "[data-testid=folder-card-#{prive.id}]", 0,
      "un dossier dont aucun projet n'est visible ne s'affiche pas"
  end

  # ISC-909 — LA BORNE DE LA RÈGLE, et la confirmation que le critère demandait.
  #
  # Le critère proposait de cacher AUSSI le dossier vide pour tout le monde.
  # Mesuré : ça casse #824. Sur l'accueil, une carte de dossier est une CIBLE DE
  # DÉPÔT — on crée un dossier ici, puis on y glisse un projet. Caché tant qu'il
  # est vide, « Nouveau dossier » produit un dossier qu'on ne revoit jamais et
  # qu'on ne peut plus remplir au geste prévu pour ça. `folders_drag_test`
  # rougit là-dessus, et c'est lui qui a tranché.
  #
  # Les mots de Michael portent sur l'ACCÈS (« si l'utilisateur n'a accès à
  # aucun projet dans un dossier ») ; un dossier vide ne cache l'accès de
  # personne, il attend son contenu.
  test "ISC-909 : un dossier RÉELLEMENT vide reste visible — c'est la cible du glisser" do
    vide = @hub.folders.create!(name: "Dossier sans projet")

    get root_path
    assert_response :success
    assert_select "[data-testid=folder-card-#{vide.id}]", 1,
      "un dossier qu'on vient de créer doit rester atteignable pour qu'on puisse le remplir"
    assert_select "[data-testid=folder-card-#{@dossier.id}]", 1, "celui qui a du contenu reste aussi"
  end

  test "ISC-909 : un dossier PEUPLÉ mais dont rien n'est visible disparaît, lui" do
    prive = @hub.folders.create!(name: "Dossier réservé")
    secret = @hub.projects.create!(name: "Chantier confidentiel", kind: "design",
                                   creator: @user, folder: prive, access: "invite_only")
    secret.project_memberships.create!(user: @user)

    autre = users(:two)
    (@hub.memberships.find_by(user: autre) || @hub.memberships.create!(user: autre, role: "member"))
      .update_column(:role, "member")
    sign_in_as autre
    post switch_hub_path(@hub)

    get root_path
    assert_response :success
    assert_select "[data-testid=folder-card-#{prive.id}]", 0,
      "il a du contenu, mais rien qui te concerne : il ne s'affiche pas"
  end

  private

  # Un événement du jour, visible depuis l'accueil et depuis le dossier : c'est
  # la matière du fil partagé. Un `Event` exige une cible — le registre, pas un
  # journal parallèle.
  def evenement_recent!
    rec = Recording.compose!(bucket: @project, creator: @user,
                             recordable: Document.new, title: "Guide de plantation")
    Event.create!(actor: @user, bucket: @project, target: rec, action: "created",
                  created_at: 1.hour.ago)
  end

  # Le fragment de la CARTE, et rien d'autre : chercher le descriptif dans la
  # page entière trouverait n'importe quel autre écrit du hub.
  def carte_html(body, project)
    Nokogiri::HTML(body).at_css("[data-testid=project-card-#{project.id}]").to_html
  end
end
