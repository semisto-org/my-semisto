require "test_helper"

# ISC-205/206 — « Paramètres du hub » : namespace unique de réglages extrait de
# l'Adminland Projecto. Couvre : accès admin-only (guard), redirections des
# anciennes pages Adminland (Anti ISC-206 — aucune surface dupliquée), et gestion
# des InterfaceGrants depuis « Personnes et rôles » (décision 2026-07-02 c).
class HubSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @admin  = users(:one) # admin de Wallonie
    @member = users(:two) # membre de Wallonie
    @hub    = hubs(:wallonie)
    @member_membership = @hub.memberships.find_by!(user: @member)
    @admin_membership  = @hub.memberships.find_by!(user: @admin)
  end

  def sign_in_admin
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  # --- Accès (admins du hub uniquement) ------------------------------------

  test "un admin ouvre les Paramètres du hub" do
    sign_in_admin
    get hub_settings_root_path
    assert_response :success
    assert_select "[data-testid=hub-settings-people-link]"
  end

  test "un membre non-admin est refusé sur les Paramètres du hub" do
    sign_in_as @member
    post switch_hub_path(@hub)

    get hub_settings_root_path
    assert_redirected_to root_path

    get hub_settings_people_path
    assert_redirected_to root_path
  end

  # --- Anti ISC-206 : anciennes pages Adminland redirigent (aucun doublon) ---

  test "les anciennes pages Adminland déplacées redirigent (301) vers /hub_settings" do
    sign_in_admin

    {
      adminland_people_path           => hub_settings_people_path,
      adminland_poles_path            => hub_settings_poles_path,
      adminland_api_tokens_path       => hub_settings_api_tokens_path,
      adminland_nova_skill_repos_path => hub_settings_nova_skill_repos_path
    }.each do |old_path, new_path|
      get old_path
      assert_response :moved_permanently, "#{old_path} devrait rediriger (301)"
      assert_redirected_to new_path
    end
  end

  test "Anti ISC-206 — une seule implémentation : l'ancienne page redirige, la nouvelle rend" do
    sign_in_admin
    # L'ancienne surface ne rend plus rien elle-même (redirection, pas de doublon).
    get adminland_people_path
    assert_response :redirect
    # La seule implémentation vit sous /hub_settings.
    get hub_settings_people_path
    assert_response :success
    assert_select "[data-testid=person-grants]"
  end

  # --- Gestion des InterfaceGrants dans « Personnes et rôles » ----------------

  # ISC-858 — les cases « Accès aux interfaces » lisent la MÊME source que le
  # sélecteur (`interface.<clé>`). Elles portaient leur propre liste de noms :
  # deux listes, deux vérités, et c'est la seconde qu'on oublie de renommer.
  test "les cases d'accès nomment les interfaces en français, sélecteur compris" do
    sign_in_admin
    get hub_settings_people_path
    assert_response :success

    libelles = css_select("[data-testid=person-grants] [data-testid^=grant-]").map { |n| n.text.strip }
    [ "Finances", "Administratif", "Contacts", "Design Labs Dashboard", "Academy" ].each do |nom|
      assert libelles.any? { |l| l.start_with?(nom) }, "« #{nom} » manque aux cases d'accès : #{libelles.inspect}"
    end
    assert_no_match(/Administratio\b|Contacto\b|\bPlanto\b|Conceptio\b|Academio\b/, response.body)
  end

  test "un admin attribue un grant hub-scopé (tracé granted_by + hub) et un Event est écrit" do
    sign_in_admin

    assert_difference [ -> { InterfaceGrant.count }, -> { Event.count } ], 1 do
      post grant_hub_settings_person_path(@member_membership, interface: "administratio")
    end
    assert_redirected_to hub_settings_people_path

    grant = @member.interface_grants.for_interface("administratio").first
    assert_equal @hub, grant.hub
    assert_equal @admin, grant.granted_by
    assert @member.reload.granted?("administratio", hub: @hub)
  end

  test "un admin révoque un grant hub-scopé" do
    sign_in_admin
    InterfaceGrant.create!(user: @member, interface: "contacto", hub: @hub, granted_by: @admin)

    assert_difference -> { InterfaceGrant.count }, -1 do
      delete revoke_grant_hub_settings_person_path(@member_membership, interface: "contacto")
    end
    assert_redirected_to hub_settings_people_path
    assert_not @member.reload.granted?("contacto", hub: @hub)
  end

  test "un admin peut s'auto-attribuer un grant (décision 2026-07-02 c)" do
    sign_in_admin

    assert_difference -> { InterfaceGrant.count }, 1 do
      post grant_hub_settings_person_path(@admin_membership, interface: "conceptio")
    end
    assert @admin.reload.granted?("conceptio", hub: @hub)
  end

  test "un membre non-admin ne peut pas attribuer de grant" do
    sign_in_as @member
    post switch_hub_path(@hub)

    assert_no_difference -> { InterfaceGrant.count } do
      post grant_hub_settings_person_path(@member_membership, interface: "administratio")
    end
    assert_redirected_to root_path
  end

  test "une interface inconnue est refusée sans créer de grant" do
    sign_in_admin
    assert_no_difference -> { InterfaceGrant.count } do
      post grant_hub_settings_person_path(@member_membership, interface: "projecto")
    end
    assert_redirected_to hub_settings_people_path
  end

  # --- Interfaces retirées de la liste (Michael, 2026-10-27) ----------------

  test "In Situ, Nurserio, Planto et Builder ne sont plus proposés dans « Accès aux interfaces »" do
    sign_in_admin
    get hub_settings_people_path
    assert_response :success
    assert_select "[data-testid=grant-financio]"
    %w[in_situ nurserio planto builder].each do |iface|
      assert_select "[data-testid=grant-#{iface}]", false, "#{iface} ne doit plus apparaître"
    end
  end

  test "une interface retirée ne s'attribue plus, et un grant existant reste intact" do
    sign_in_admin
    InterfaceGrant.create!(user: @member, interface: "nurserio", hub: @hub, granted_by: @admin)

    assert_no_difference -> { InterfaceGrant.count } do
      post grant_hub_settings_person_path(@member_membership, interface: "planto")
      delete revoke_grant_hub_settings_person_path(@member_membership, interface: "nurserio")
    end
    assert @member.reload.granted?("nurserio", hub: @hub), "le grant existant n'est pas touché"
  end

  # --- Email de connexion + présence « Vu en ligne » -------------------------

  test "« Personnes et rôles » affiche l'email de connexion et la présence « Vu en ligne »" do
    sign_in_admin
    @admin.update_column(:last_seen_at, 3.days.ago) # présence connue
    @member.update_column(:last_seen_at, nil)       # jamais vu

    get hub_settings_people_path
    assert_response :success
    # L'email DE CONNEXION (users.email_address) est rendu, distinctement.
    assert_select "[data-testid=person-login-email]"
    assert_match @admin.email_address, response.body
    # Présence : temps relatif FR pour l'un, « jamais » pour l'autre.
    assert_select "[data-testid=person-last-seen]"
    assert_match "Vu en ligne : il y a", response.body
    assert_match "Vu en ligne : jamais", response.body
  end
end
