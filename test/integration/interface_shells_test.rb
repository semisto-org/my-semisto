require "test_helper"

# ISC-201/202/230 — shells de la constellation : accès par grant, /network superadmin,
# switcher limité aux apps accessibles, Projecto toujours présent.
class InterfaceShellsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one) # admin de Wallonie
    @hub = hubs(:wallonie)
  end

  def sign_in_wallonie
    sign_in_as @user
    post switch_hub_path(@hub) # Current.hub déterministe
  end

  # --- Accès par grant (ISC-202) --------------------------------------------

  test "a hub interface refuses a user without the grant" do
    sign_in_wallonie
    get conceptio_root_path
    assert_redirected_to root_path
  end

  test "a hub interface opens with the grant and sets Current.interface" do
    # Depuis la phase 7b.1, Conceptio atterrit sur sa liste de designs comme les
    # autres lentilles (Academio/Administratio/Planto) : plus d'interface-home
    # squelette. Ce qui reste testé ici est le garde de grant + Current.interface.
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)
    sign_in_wallonie
    get conceptio_root_path
    assert_redirected_to conceptio_designs_path
    follow_redirect!
    assert_response :success
  end

  test "administratio (finances) lands on the overview with the grant" do
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    sign_in_wallonie
    get administratio_root_path
    # L'accueil est refait en v2 ; l'écran v1 reste servi le temps du retrait.
    assert_redirected_to "/app/administratif"
    get administratio_overview_path
    assert_redirected_to "/app/administratif"
  end

  test "planto (global) is read-open: any signed-in user lands on the dashboard" do
    # Phase 7 — la LECTURE de Planto est ouverte à tout User connecté (sans grant) ;
    # la racine est le tableau de bord de complétude (ISC-800), le tableur des
    # espèces à un clic. Le grant `planto` ne gouverne que l'ÉCRITURE (couverte
    # par planto_web_test).
    sign_in_wallonie
    get planto_root_path
    assert_response :success
    assert_select "[data-testid=planto-home]"
    get planto_species_index_path
    assert_response :success
    assert_select "[data-testid=planto-grid]"
  end

  # --- /network superadmin (ISC-237 amorce) ----------------------------------

  test "network refuses a non-superadmin" do
    sign_in_wallonie
    get network_root_path
    assert_redirected_to root_path
  end

  test "network lands a superadmin directly on the hubs list (no skeleton)" do
    @user.update!(superadmin: true)
    sign_in_wallonie
    get network_root_path
    assert_redirected_to "/app/network/hubs"
  end

  # --- En-tête façon Basecamp (2026-08-17) -----------------------------------

  test "l'Accueil de l'en-tête ramène à l'accueil de la lentille courante" do
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)
    sign_in_wallonie
    get conceptio_designs_path
    assert_response :success
    assert_select "header a[data-testid=home-button][href=?]", "/conceptio"
    # Le centre porte le NOM de la lentille et ouvre le menu de saut.
    assert_select "header [data-testid=jump-menu-trigger]", text: /#{I18n.t("interface.conceptio")}/
    # La droite ne porte que le lanceur de notifications, qui ouvre la sidebar.
    assert_select "header [data-testid=notif-launcher]", 1
    assert_select "[data-testid=notifications-sidebar]", 1, "la sidebar est rendue sur les lentilles aussi"
  end

  test "sur Projecto, l'Accueil reste la racine et le centre dit « Projecto »" do
    sign_in_wallonie
    get root_path(ancienne: 1)
    assert_select "header a[data-testid=home-button][href=?]", "/"
    assert_select "header [data-testid=jump-menu-trigger]", text: /#{I18n.t("interface.projecto")}/
    assert_select "header [data-testid=notif-launcher]", 1
  end

  # --- Navigation (ISC-230) -------------------------------------------------
  # Le sélecteur d'apps est parti avec l'ancienne interface (2026-10-24) : la
  # barre du cadre porte les mêmes destinations, selon les mêmes droits.

  test "the cadre on Projecto lists only accessible apps, Projecto always present" do
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    sign_in_wallonie
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cadre]"
    assert_select "[data-testid=cadre-accueil][href=?][aria-current=page]", "/" # le logo, toujours présent
    assert_select "[data-testid=cadre-contacto]"                   # granté
    assert_select "[data-testid=cadre-administratio]", false       # non granté → absent
    assert_select "[data-testid=cadre-network]", false             # non superadmin → absent
  end

  test "Anti: a user with no grants sees no app entry but Projecto" do
    sign_in_wallonie
    get root_path(ancienne: 1)
    assert_select "[data-testid=cadre-accueil][href=?]", "/"
    # Phase 7 — lecture ouverte à tous, mais gelé depuis l'étape 8 : hors barre.
    assert_select "[data-testid=cadre-planto]", false
    %w[administratio contacto conceptio network].each do |k|
      assert_select "[data-testid=cadre-#{k}]", false # hub/superadmin → grant requis
    end
  end

  test "the active app is marked in the cadre (aria-current)" do
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)
    sign_in_wallonie
    get conceptio_designs_path # la racine redirige désormais ici (phase 7b.1)
    assert_select "[data-testid=cadre-conceptio][aria-current=page]"
  end

  # --- La feuille de Lexxy sur le shell des lentilles (#1240) ----------------

  # Une lentille rend le MÊME `shared/rich_editor` que le layout `application`
  # (notes internes du Builder, fil de commentaires de n'importe quel recording).
  # La MÉCANIQUE de l'éditeur — barre en flex, boutons dimensionnés, texte
  # d'invite (`content: attr(placeholder)`) — vit dans la feuille du gem et
  # n'est injectée par aucun JS : le layout DOIT la lier. Garde à deux sous, en
  # face du banc navigateur (`builder_editor_frame_test`) qui, lui, mesure le
  # rendu : celle-ci dit tout de suite lequel des deux layouts a perdu sa ligne.
  test "the lens layout links Lexxy's stylesheet, like the application layout" do
    sign_in_wallonie
    get builder_root_path
    follow_redirect! while response.redirect?
    assert_response :success
    assert_select "link[rel=stylesheet][href*=?]", "lexxy", 1,
                  "sans la feuille de Lexxy, la barre des éditeurs retombe en `display: inline`"
  end
end
