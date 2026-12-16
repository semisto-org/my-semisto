require "test_helper"

# Refonte, étape 3 (Michael, 2026-10-16) — LE CADRE UNIQUE : une seule barre,
# groupée par rôle. Depuis le 2026-10-24, il n'y a plus d'ancienne interface.
class CadreTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @michael = users(:one)
    @michael.update!(superadmin: true)
    @equipier = users(:two)
    @equipier.update!(superadmin: false)
    @equipier.interface_grants.destroy_all
    Membership.find_or_create_by!(user: @equipier, hub: @hub) { |m| m.role = "member" }
  end

  # Étape 8 (Michael, 2026-10-18) — le cadre est la norme, pour tout le monde.
  test "par défaut, le cadre est allumé pour toute personne connectée" do
    sign_in_as @equipier
    post switch_hub_path(@hub)
    get root_path(ancienne: 1)
    assert_response :success
    assert Cadre.actif?(@equipier)
    assert_select "[data-testid=cadre]"
    assert_select "body.tn-avec-cadre"
    assert_select "[data-testid=app-switcher-root]", 0
  end

  test "sur téléphone, la même navigation s'ouvre en tiroir depuis l'en-tête" do
    sign_in_as @equipier
    post switch_hub_path(@hub)
    get root_path(ancienne: 1)
    assert_select "body[data-controller~=cadre-tiroir]"
    assert_select "header [data-testid=cadre-tiroir-ouvrir][data-action=?]", "cadre-tiroir#ouvrir"
    assert_select "[data-testid=cadre-tiroir].hidden.lg\\:hidden" do
      assert_select "[data-testid=cadre-accueil][href=?]", "/"
      assert_select "[data-testid=cadre-tiroir-fermer]"
      # Les services restent dans l'en-tête du téléphone, pas en double ici.
      assert_select "[data-testid=cadre-services]", 0
    end
  end

  # Michael, 2026-10-24 — l'ancienne interface est retirée. Une préférence
  # `nouvelle_interface: false` posée avant par un superadmin n'est plus lue, et
  # l'interrupteur n'a plus d'adresse.
  test "plus d'ancienne interface : ni interrupteur, ni sélecteur, même pour un superadmin" do
    @michael.remember_view_preference!("nouvelle_interface", false)
    assert Cadre.actif?(@michael.reload)
    sign_in_as @michael
    post switch_hub_path(@hub)
    get root_path(ancienne: 1)
    assert_select "[data-testid=cadre]"
    assert_select "[data-testid=app-switcher-root]", 0
    assert_select "[data-testid=cadre-ancienne-interface]", 0
    assert_not Rails.application.routes.url_helpers.respond_to?(:nouvelle_interface_path)
  end

  test "les apps gelées quittent la barre sans fermer leur porte" do
    sign_in_as @michael
    post switch_hub_path(@hub)
    get root_path(ancienne: 1)
    Interface::FROZEN_SHELLS.each do |cle|
      assert_select "[data-testid=cadre-#{cle}]", 0, cle
    end
    # Le droit, lui, n'a pas bougé : une adresse directe ouvre toujours l'app.
    assert Interface.accessible?("planto", @equipier)
  end

  test "les sections suivent les droits : travail pour l'équipe, apps selon les grants" do
    InterfaceGrant.create!(user: @equipier, interface: "academio", hub: @hub)
    sign_in_as @equipier
    post switch_hub_path(@hub)
    get root_path(ancienne: 1)

    assert_select "[data-testid=cadre-section-travail]"
    assert_select "[data-testid=cadre-accueil][href=?][aria-current=page]", "/"
    # 2026-10-27 — la Messagerie s'ouvre depuis la My Bar, plus depuis la barre.
    assert_select "[data-testid=cadre] [data-testid=cadre-messagerie]", 0
    assert_select "[data-testid=cadre-academio][href=?]", "/academio"
    # 2026-10-27 — Academy vit dans « Tableaux de bord ».
    assert_select "[data-testid=cadre-section-tableaux] [data-testid=cadre-academio]"
    assert_select "[data-testid=cadre-section-travail] [data-testid=cadre-academio]", 0
    # Ni Finances ni Réseau sans droit — pas même grisés.
    assert_select "[data-testid=cadre-financio]", 0
    assert_select "[data-testid=cadre-network]", 0
  end

  # 2026-10-28 (Michael : « par cohérence entre l'usage pro et l'usage
  # membre, c'est mieux d'avoir deux contenus de sidebar ») — le hub dans
  # l'app, l'espace membre dans le portail ; un interrupteur passe de l'un à
  # l'autre.
  test "dans l'app, la barre du hub : titre, logo vers les projets, ni Accueil ni Projets ni Mes heures" do
    sign_in_as @michael
    post switch_hub_path(@hub)
    get activity_feed_path
    assert_select "[data-testid=cadre] [data-testid=cadre-titre]", text: "Semisto Hub"
    assert_select "[data-testid=cadre] [data-testid=cadre-accueil][href=?]", "/"
    assert_select "[data-testid=cadre] [data-testid=cadre-accueil][aria-current]", 0
    assert_select "[data-testid=cadre] .my-nav-item[data-testid=cadre-accueil]", 0
    assert_select "[data-testid=cadre] [data-testid=cadre-projets]", 0
    assert_select "[data-testid=cadre] [data-testid=cadre-heures]", 0
    assert_select "[data-testid=cadre] [data-testid=cadre-section-espace]", 0
    assert_select "[data-testid=cadre] [data-testid=cadre-directory]", 0
    assert_select "[data-testid=cadre-activite][aria-current=page]"
    # « Agenda » s'appelle « Calendrier ».
    assert_select "[data-testid=cadre] [data-testid=cadre-agenda][href=?][data-cadre-libelle=?]", "/app/agenda", "Calendrier"
    # L'avatar ne vit que dans la barre de l'espace membre.
    assert_select "[data-testid=cadre] [data-testid=cadre-identity]", 0
  end

  test "l'interrupteur « Membre / Hub » : le hub allumé dans l'app, l'espace membre vers le portail" do
    sign_in_as @michael
    post switch_hub_path(@hub)
    get activity_feed_path
    assert_select "[data-testid=cadre] [data-testid=cadre-interrupteur]" do
      assert_select "[data-testid=cadre-interrupteur-hub][href=?][aria-current=true]", "/"
      assert_select "[data-testid=cadre-interrupteur-membre][href=?]", "/my"
      assert_select "[data-testid=cadre-interrupteur-membre][aria-current]", 0
      # 2026-10-28 (Michael) — l'infobulle du côté hub nomme le hub courant.
      assert_select "[data-testid=cadre-interrupteur-hub][data-cadre-libelle=?]", @hub.name
      assert_select "[data-testid=cadre-interrupteur-membre][data-cadre-libelle=?]", "Espace membre (My Semisto)"
    end
    # 2026-10-28 (Michael) : tout en bas de la barre, dans le pied qui ne
    # défile pas, après Feedback.
    assert_select "[data-testid=cadre] [data-testid=cadre-pied] [data-testid=cadre-interrupteur]"
    assert_select "[data-testid=cadre] [data-testid=cadre-defilement] [data-testid=cadre-interrupteur]", 0
    pied = css_select("[data-testid=cadre] [data-testid=cadre-pied]").first
    assert_equal "cadre-interrupteur", pied.element_children.last["data-testid"]
  end

  test "l'interrupteur demande les deux mondes : un compte dans un hub et un espace membre" do
    portail = ->(sub) { "/my#{sub}" }
    assert_not Cadre::Navigation.new(user: @equipier, member: nil, hub: @hub, portail: portail).interrupteur?
    sans_hub = User.create!(email_address: "sans-hub@example.com", password: "password")
    assert_not Cadre::Navigation.new(user: sans_hub, member: @michael.member, hub: nil, portail: portail, mode: :membre).interrupteur?
    assert Cadre::Navigation.new(user: @michael, member: @michael.member, hub: @hub, portail: portail).interrupteur?
  end

  test "dans My Semisto, la barre de l'espace membre" do
    sign_in_as @michael
    # L'accueil et l'annuaire renvoient vers l'app React, même en prise d'identité : la
    # page v1 du membre, avec son cadre, se lit encore avec `?ancienne=1`.
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@michael.member) }
    assert_redirected_to "/my"
    get "/my", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=cadre]"
    assert_select "[data-testid=cadre] [data-testid=cadre-titre]", text: "My Semisto"
    assert_select "[data-testid=cadre] [data-testid=cadre-accueil][href=?][aria-current=page]", "/my"
    assert_select "[data-testid=cadre] [data-testid=cadre-section-espace]"
    assert_select "[data-testid=cadre] [data-testid=cadre-directory][href=?]", "/my/directory"
    %w[travail tableaux outils gestion].each do |cle|
      assert_select "[data-testid=cadre] [data-testid=cadre-section-#{cle}]", 0, cle
    end
    assert_select "[data-testid=cadre] [data-testid=cadre-interrupteur-membre][aria-current=true]"
    assert_select "[data-testid=cadre] [data-testid=cadre-interrupteur-hub][href=?]", "/"
    assert_select "[data-testid=cadre] [data-testid=cadre-pied] [data-testid=cadre-identity][href=?]", "/my/profile"
    assert_select ".my-sidebar-stripe", 0 # ni l'ancienne barre du portail, ni le filet dégradé (redesign 2026-10-24)
  end

  test "les lentilles portent la barre aussi" do
    InterfaceGrant.create!(user: @michael, interface: "contacto", hub: @hub)
    sign_in_as @michael
    post switch_hub_path(@hub)
    get edit_contacto_contact_path(@hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Sonde"), ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cadre-contacto][aria-current=page]"
  end

  # Administratif façon Stripe (Michael, 2026-10-20 : « sa propre barre ») — dans
  # Administratif, sa barre remplace celle du cadre, avec un retour à My Semisto.
  test "Administratif remplace la barre du cadre par la sienne" do
    InterfaceGrant.create!(user: @michael, interface: "administratio", hub: @hub)
    sign_in_as @michael
    post switch_hub_path(@hub)
    get "/administratio/deadlines?ancienne=1"
    assert_response :success
    assert_select "[data-testid=administratio-barre]", minimum: 1
    assert_select "[data-testid=administratio-tab-deadlines][aria-current=page]", minimum: 1
    assert_select "[data-testid=administratio-retour]", minimum: 1
    assert_select "[data-testid=cadre-administratio]", 0
    assert_select "[data-testid=administratio-tab-reconciliation]", minimum: 1
    assert_select "[data-testid=administratio-creer]", 1
  end

  test "sur l'hôte dédié My Semisto, le portail garde sa barre" do
    member = @michael.member
    ENV["MY_SEMISTO_HOST"] = "my.example.com"
    host! "my.example.com"
    get "/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cadre]", 0
  ensure
    ENV.delete("MY_SEMISTO_HOST")
  end

  test "une racine ne s'allume qu'à son adresse exacte, une section sur ses sous-pages" do
    racine = Cadre::Navigation::Entree.new(:projets, "x", "/", "#000", :projets, %w[/ /projects])
    assert racine.active?("/")
    assert racine.active?("/projects/12")
    assert_not racine.active?("/messaging")
    portail = Cadre::Navigation::Entree.new(:home, "x", "/my", "#000", :home, %w[/my/])
    assert portail.active?("/my")
    assert_not portail.active?("/my/directory")
  end

  # 2026-10-24 (Michael) — à 1440×900, l'entrée Playbook poussait « Me
  # déconnecter » hors de l'écran ; le 2026-10-27, le pied collé se posait
  # PAR-DESSUS la fin de la navigation. La navigation défile dans sa propre
  # zone, le pied (profil) vit dessous, hors défilement ; « Me déconnecter »
  # est sur « Mon profil ».
  test "le pied de la barre vit hors de la zone qui défile, sans déconnexion" do
    sign_in_as @michael
    get "/my/from-app", params: { retour: "/my/profile?ancienne=1" }
    follow_redirect!
    assert_select "[data-testid=cadre] [data-testid=cadre-defilement].overflow-y-auto nav"
    assert_select "[data-testid=cadre] [data-testid=cadre-defilement] [data-testid=cadre-pied]", 0
    assert_select "[data-testid=cadre] [data-testid=cadre-pied].flex-none [data-testid=cadre-identity]"
    assert_select "[data-testid=cadre] button", text: I18n.t("my_semisto.nav.logout"), count: 0
  end

  # 2026-10-27 (Michael) — les Sondages, nés dans l'Academy, servent à toute
  # l'équipe : une entrée d'« Outils », sans droit d'app.
  # 2026-10-28 (Michael) — l'entrée mène à « Outils d'équipe », dont les
  # Sondages sont une sous-page ; elle reste allumée sur les sondages.
  test "« Outils d'équipe » dans « Outils » pour tout membre de l'équipe" do
    sign_in_as @equipier
    post switch_hub_path(@hub)
    get calendar_path(ancienne: 1)
    # La page « Outils d'équipe » est en React : l'entrée y mène directement.
    assert_select "[data-testid=cadre] [data-testid=cadre-section-outils] a[data-testid=cadre-outils_equipe][href=?]", "/app/outils"
    assert_select "[data-testid=cadre] a[data-testid=cadre-sondages]", 0
    get team_tools_path
    assert_redirected_to "/app/outils"
    # Les Sondages sont en React : leur adresse v1 y mène.
    get polls_path
    assert_redirected_to "/app/outils/sondages"
  end

  test "dans l'app, les sections du hub, sans filet « Accès réservé »" do
    InterfaceGrant.create!(user: @michael, interface: "conceptio", hub: @hub)
    InterfaceGrant.create!(user: @michael, interface: "financio", hub: @hub)
    sign_in_as @michael
    post switch_hub_path(@hub)
    get activity_feed_path
    ordre = css_select("[data-testid=cadre] nav [data-testid^=cadre-section-]").map { |n| n["data-testid"].delete_prefix("cadre-section-") }
    assert_equal %w[travail tableaux gestion outils], ordre
    assert_select "[data-testid=cadre-acces-reserve]", 0
    assert_select "[data-testid=cadre-pour-tous]", 0
    # « Design Labs Dashboard » (Conceptio) rejoint l'Academy dans « Tableaux de bord ».
    assert_select "[data-testid=cadre-section-tableaux] [data-testid=cadre-conceptio]", text: /Design Labs Dashboard/
    assert_select "[data-testid=cadre-section-outils] [data-testid=cadre-conceptio]", 0
    # « Mon adhésion » est un onglet du profil ; les notifications sont dans la My Bar.
    assert_select "[data-testid=cadre] [data-testid=cadre-membership]", 0
    assert_select "[data-testid=cadre] [data-testid=cadre-notifications]", 0
    assert_select "[data-testid=my-bar] [data-testid=my-bar-cloche] [data-testid=cadre-notifications]", 1
  end

  # 2026-10-28 (Michael) — « on garde uniquement la version réduite aux
  # icônes » : plus de bouton pour déplier, plus de cookie relu.
  test "la barre est toujours réduite aux icônes, chacune nommée en infobulle" do
    sign_in_as @equipier
    post switch_hub_path(@hub)
    cookies[:cadre_large] = "1"
    get root_path(ancienne: 1)
    assert_select "html.tn-cadre-large", 0
    assert_select "[data-testid=cadre-bascule]", 0
    assert_select "[data-testid=cadre][data-controller~=cadre-infobulle]"
    assert_select "[data-testid=cadre-agenda][data-cadre-libelle=?]", "Calendrier"
    assert_select "[data-testid=cadre-accueil][data-cadre-libelle=?]", "Semisto Hub"
  end
end
