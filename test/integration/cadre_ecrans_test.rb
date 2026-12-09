require "test_helper"

# Refonte, étape 5 — LES ÉCRANS ENTRENT DANS LE CADRE, un par un. Le premier
# est la Messagerie : sur grand écran, l'en-tête du haut se replie et ses trois
# services (Rechercher ⌘J, Notifications, Feedback) montent dans la barre
# latérale. Sur téléphone, la barre n'existe pas : l'en-tête reste.
class CadreEcransTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @michael = users(:one)
    @michael.update!(superadmin: true)
    # Le Feedback écrit au destinataire des retours (décision 2026-10-17).
    @hub.memberships.create!(role: "admin",
                             user: User.create!(email_address: User::FEEDBACK_RECIPIENT_EMAIL, full_name: "Michael Brasseur", password: "secret-pass-123"))
    sign_in_as @michael
    post switch_hub_path(@hub)
  end

  test "tous les écrans sont dans le cadre, sauf les outils gelés" do
    assert Cadre.ecran_entre?("messagerie")
    assert Cadre.ecran_entre?("projects")
    assert Cadre.ecran_entre?("projects/quotes"), "un nom couvre ses sous-contrôleurs"
    assert Cadre.ecran_entre?("todolists")
    assert Cadre.ecran_entre?("vaults")
    assert Cadre.ecran_entre?("my_events")
    assert Cadre.ecran_entre?("calendar")
    assert Cadre.ecran_entre?("schedule_entries/meeting_notes")
    assert Cadre.ecran_entre?("my_timesheets")
    assert Cadre.ecran_entre?("timesheets")
    assert Cadre.ecran_entre?("academio/activities")
    assert Cadre.ecran_entre?("participant_lists/attendances")
    assert Cadre.ecran_entre?("financio/treasury")
    assert Cadre.ecran_entre?("administratio/expenses")
    assert Cadre.ecran_entre?("contacto/contacts")
    assert Cadre.ecran_entre?("network/hubs")
    assert Cadre.ecran_entre?("conceptio/designs")
    assert_not Cadre.ecran_entre?("planto/species"), "Planto est gelé (étape 8)"
    assert Cadre.ecran_entre?("activity")
    assert Cadre.ecran_entre?("hub_settings/people")
    assert Cadre.ecran_entre?("reports")
    assert_not Cadre.ecran_entre?("builder"), "un outil gelé garde son en-tête"
    assert_not Cadre.ecran_entre?("builder/requests")
    assert_not Cadre.ecran_entre?("nurserio/orders")
    assert Cadre.ecran_entre?("builderx"), "un préfixe s'arrête à la barre oblique"
  end

  test "dans le cadre, la liste des projets et la page d'un projet replient l'en-tête" do
    get root_path
    assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
    assert_select "[data-testid=cadre-services]", 1

    projet = Project.create!(hub: @hub, name: "Chantier du cadre", kind: "circle", creator: @michael)
    get project_path(projet)
    assert_response :success
    assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
    assert_select "[data-testid=cadre-services]", 1
  end

  test "dans le cadre, la Messagerie replie l'en-tête et porte ses services dans la barre" do
    get messagerie_path
    assert_response :success

    # L'en-tête reste dans la page pour le téléphone, replié sur grand écran.
    assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
    assert_select "header [data-testid=notif-launcher]", 1

    assert_select "[data-testid=cadre] [data-testid=cadre-services]", 1 do
      assert_select "[data-testid=cadre-recherche]", 1
    end
    # 2026-10-27 — les notifications ont quitté la barre pour la My Bar.
    assert_select "[data-testid=my-bar] #notifications_launcher_cadre[data-testid=cadre-notifications]", 1
    assert_select "[data-testid=cadre] [data-testid=cadre-feedback]", 1
    assert_select "header [data-testid=feedback-launcher]", 1
  end

  test "dans le cadre, le calendrier du hub replie l'en-tête" do
    get calendar_path
    assert_response :success
    assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
    assert_select "[data-testid=cadre-services]", 1
  end

  test "dans le cadre, Mes heures replie l'en-tête" do
    get my_timesheets_path
    assert_response :success
    assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
    assert_select "[data-testid=cadre-services]", 1
  end

  test "dans le cadre, l'Academy (layout des lentilles) replie l'en-tête" do
    InterfaceGrant.find_or_create_by!(user: @michael, interface: "academio", hub: @hub)
    get academio_activities_path
    assert_response :success
    assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
    assert_select "[data-testid=cadre-services]", 1
  end

  # F8 : la lentille Finances est en v2 ; son adresse v1 y mène, requête comprise.
  test "la lentille Finances v1 mène à la v2" do
    InterfaceGrant.find_or_create_by!(user: @michael, interface: "financio", hub: @hub)
    get financio_root_path(structure_id: "all")
    assert_redirected_to "/app/finances?structure_id=all"
  end

  test "dans le cadre, la Gestion (Contacts, Réseau) replie l'en-tête" do
    %w[contacto].each { |i| InterfaceGrant.find_or_create_by!(user: @michael, interface: i, hub: @hub) }
    # Réseau : la liste des savoirs est en React ; l'édition d'un savoir reste un écran v1.
    savoir = NovaSkill.create!(hub: nil, title: "Savoir de sonde", body: "<p>Un savoir.</p>")
    [ contacto_contacts_path, edit_network_nova_skill_path(savoir) ].each do |chemin|
      get chemin
      follow_redirect! if response.redirect?
      assert_response :success, chemin
      assert request.path.start_with?(chemin), "#{chemin} → #{request.path}"
      assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
      assert_select "[data-testid=cadre-services]", 1
    end
  end

  # Administratif façon Stripe — Administratif replie aussi l'en-tête ; ses
  # services (recherche, notifications) montent dans SA barre du haut.
  test "dans le cadre, Administratif replie l'en-tête et porte ses services en haut" do
    InterfaceGrant.find_or_create_by!(user: @michael, interface: "administratio", hub: @hub)
    # La racine mène à l'accueil v2 ; un écran v1 de la lentille porte le cadre.
    get administratio_caisse_path
    assert_response :success
    assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
    assert_select "[data-testid=administratio-barre-haut] [data-testid=cadre-recherche]", 1
    assert_select "[data-testid=administratio-barre-haut] [data-testid=cadre-notifications]", 1
    # Une seule cloche dans Administratif : la My Bar ne double pas la sienne.
    assert_select "#notifications_launcher_cadre", 1
  end

  test "dans le cadre, les Outils (Conception) replient l'en-tête" do
    InterfaceGrant.find_or_create_by!(user: @michael, interface: "conceptio", hub: @hub)
    [ conceptio_root_path ].each do |chemin|
      get chemin
      follow_redirect! if response.redirect?
      assert_response :success, chemin
      assert request.path.start_with?(chemin), "#{chemin} → #{request.path}"
      assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
      assert_select "[data-testid=cadre-services]", 1
    end
  end

  test "dans le cadre, le reste suit : Activité, Réglages du hub, rapports, notifications, Mes tâches" do
    [ activity_feed_path, hub_settings_root_path, reports_path, notifications_path, my_tasks_path ].each do |chemin|
      get chemin
      follow_redirect! if response.redirect?
      assert_response :success, chemin
      assert request.path.start_with?(chemin), "#{chemin} → #{request.path}"
      assert_select "header[data-tn-entete=shell].lg\\:hidden", 1
      assert_select "[data-testid=cadre-services]", 1
    end
  end

  test "un outil gelé garde son en-tête, sans services dans la barre" do
    get builder_root_path
    assert_response :success
    assert_select "[data-testid=cadre]", 1
    assert_select "header[data-tn-entete=shell].lg\\:hidden", 0
    assert_select "[data-testid=cadre-services]", 0
    assert_select "[data-testid=cadre-feedback]", 0
  end

  test "avec le cadre, la My Bar couvre toute la largeur, barre latérale comprise" do
    get root_path
    assert_select "[data-testid=cadre]", 1
    assert_select "footer.tn-my-bar.inset-x-0", 1
    assert_select "footer.tn-my-bar.tn-cadre-decale", 0
  end

  test "la pastille de la barre suit le non-lu, et la diffusion la remplace aussi" do
    eteint = ApplicationController.render(partial: "shared/notifications_launcher",
      locals: { notifications: 0, pings: 0, chats: 0, cadre: true })
    allume = ApplicationController.render(partial: "shared/notifications_launcher",
      locals: { notifications: 1, pings: 0, chats: 0, cadre: true })
    assert_includes eteint, %(id="notifications_launcher_cadre")
    assert_not_includes eteint, "cadre-notifications-dot"
    assert_includes allume, "cadre-notifications-dot"

    file = ReadingQueue.for(@michael, @hub)
    charge = ApplicationController.render(partial: "shared/unread_broadcast", formats: [ :turbo_stream ],
      locals: file.tally.to_locals.merge(a_lire: file, viewer: @michael))
    assert_includes charge, %(target="notifications_launcher")
    assert_includes charge, %(target="notifications_launcher_cadre")
  end
end
