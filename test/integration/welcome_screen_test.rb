require "test_helper"

# ISC-918→924 (#1045) — L'ÉCRAN D'ACCUEIL DE L'ÉQUIPE.
#
# Ce banc garde les invariants qui rendent un écran PUBLIC acceptable : il
# n'existe que sur décision, il ne montre que qui n'a jamais rejoint, et le
# formulaire de mot de passe n'est atteignable que par la confirmation.
#
# Le piège de ce banc : `sign_in_as` CRÉE une session, donc l'utilisateur cesse
# aussitôt d'être « jamais rejoint ». Les personnes en attente sont donc des
# comptes fabriqués ici, jamais les fixtures qu'on connecte par ailleurs.
class WelcomeScreenTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)
    @attendue = creer_membre(@hub, "attendue@example.com", "Alice Attendue")
  end

  # ── ISC-918 — L'écran n'existe que sur décision ────────────────────────────
  test "éteint, /welcome rend 404 et n'annonce rien" do
    get "/welcome"
    assert_response :not_found
  end

  test "allumé, /welcome répond sans authentification" do
    allumer!
    get "/welcome"
    assert_response :success
    assert_match @attendue.display_name, @response.body
  end

  test "l'interrupteur s'actionne depuis les réglages du hub" do
    # Un admin membre de CE hub seulement : `users(:one)` est admin de deux hubs
    # et `current_membership` retient le premier par id — le banc porterait
    # alors sur Catalunya sans le dire, et prouverait autre chose que ce qu'il
    # annonce.
    sign_in_as admin_du_hub
    patch hub_settings_welcome_screen_path, params: { enabled: "1" }
    assert WelcomeScreen.enabled?(@hub.reload)

    patch hub_settings_welcome_screen_path, params: { enabled: "0" }
    assert_not WelcomeScreen.enabled?(@hub.reload)
  end

  test "un membre non-admin ne touche pas à l'interrupteur" do
    membre = creer_membre(@hub, "simple@example.com", "Fred Simple")
    sign_in_as membre
    patch hub_settings_welcome_screen_path, params: { enabled: "1" }
    assert_not WelcomeScreen.enabled?(@hub.reload), "seuls les admins du hub allument"
  end

  test "allumer n'écrase pas les autres réglages du hub" do
    @hub.update!(settings: { "conceptio" => { "garde" => "moi" } })
    WelcomeScreen.store!(@hub, true)
    assert_equal({ "garde" => "moi" }, @hub.reload.settings["conceptio"])
  end

  # ── ISC-919 — La liste ne montre que qui n'a jamais rejoint ────────────────
  test "une personne déjà connectée ne figure pas dans la liste" do
    allumer!
    deja = creer_membre(@hub, "deja@example.com", "Bob Déjà")
    deja.sessions.create!

    get "/welcome"
    assert_response :success
    assert_no_match deja.display_name, @response.body
    assert_match @attendue.display_name, @response.body
  end

  test "last_seen_at seul suffit à sortir de la liste" do
    allumer!
    vu = creer_membre(@hub, "vu@example.com", "Carla Vue")
    vu.update_column(:last_seen_at, Time.current)

    get "/welcome"
    assert_no_match vu.display_name, @response.body
  end

  test "Nova et les comptes techniques n'apparaissent jamais" do
    allumer!
    nova = User.nova
    Membership.create!(user: nova, hub: @hub, role: "member")

    get "/welcome"
    assert_response :success
    # On vise LA LIGNE, pas la page : « Nova » est aussi le nom d'une étape du
    # fil du parcours, et un `assert_no_match "Nova"` sur tout le corps
    # rougirait sur le libellé de l'étape — un test qui ment sur ce qu'il garde.
    assert_no_match "welcome-person-#{nova.id}", @response.body
    assert_no_match nova.email_address, @response.body
  end

  test "les membres d'un autre hub n'apparaissent pas" do
    allumer!
    ailleurs = creer_membre(@autre_hub, "ailleurs@example.com", "Dora Ailleurs")

    get "/welcome"
    assert_no_match ailleurs.display_name, @response.body
  end

  # ── ISC-920 — Un écran de confirmation entre le clic et le mot de passe ────
  test "le formulaire de mot de passe est inatteignable sans la confirmation" do
    allumer!
    get welcome_password_path
    assert_response :not_found
  end

  test "la confirmation montre le nom, l'email, et ouvre le formulaire" do
    allumer!
    get welcome_confirm_path(@attendue)
    assert_response :success
    assert_match @attendue.email_address, @response.body

    post welcome_identify_path(@attendue)
    assert_redirected_to welcome_password_path
    get welcome_password_path
    assert_response :success
  end

  test "une personne hors liste n'est pas joignable par la confirmation" do
    allumer!
    @admin.sessions.create!
    get welcome_confirm_path(@admin)
    assert_response :not_found
  end

  # ── ISC-921 — Poser son mot de passe ouvre la session ─────────────────────
  test "poser son mot de passe connecte et fait sortir de la liste" do
    allumer!
    post welcome_identify_path(@attendue)
    post welcome_password_path, params: { password: "chouette-mot-de-passe", password_confirmation: "chouette-mot-de-passe" }
    assert_redirected_to welcome_projects_path

    assert @attendue.reload.authenticate("chouette-mot-de-passe"), "le mot de passe posé doit être celui du compte"
    assert @attendue.last_seen_at.present?, "ISC-921 — last_seen_at est posé dans la requête qui valide"

    # Elle a quitté la liste : c'est ce qui referme la fenêtre toute seule.
    assert_not WelcomeScreen.pending(@hub).exists?(id: @attendue.id)

    # Et la session est bien ouverte : l'écran suivant est servi.
    get welcome_projects_path
    assert_response :success
  end

  test "une confirmation qui ne concorde pas ne pose rien" do
    allumer!
    post welcome_identify_path(@attendue)
    post welcome_password_path, params: { password: "un-mot-de-passe", password_confirmation: "un-autre" }
    assert_response :unprocessable_entity
    assert WelcomeScreen.pending(@hub).exists?(id: @attendue.id), "elle reste en attente"
  end

  # ── ISC-922 — Le parcours montre ses VRAIS projets ────────────────────────
  test "deux personnes voient deux listes de projets" do
    allumer!
    projet = Project.create!(hub: @hub, name: "Jardin des Fraises", kind: "circle",
                             creator: @admin, access: "invite_only")
    ProjectMembership.create!(project: projet, user: @attendue)

    entrer!(@attendue)
    get welcome_projects_path
    assert_response :success
    assert_match "Jardin des Fraises", @response.body

    autre = creer_membre(@hub, "autre@example.com", "Emma Autre")
    entrer!(autre)
    get welcome_projects_path
    assert_response :success
    assert_no_match "Jardin des Fraises", @response.body
  end

  # ── ISC-923 — Trois écrans de découverte, sautables ───────────────────────
  test "les trois découvertes se servent, et une étape inconnue est un 404" do
    allumer!
    entrer!(@attendue)

    %w[nova tools meeting].each do |etape|
      get welcome_discover_path(etape)
      assert_response :success, "l'écran de découverte #{etape} doit se servir"
    end

    get welcome_discover_path("licorne")
    assert_response :not_found
  end

  # ── ISC-924 — L'arrivée est une fête, et elle ne revient pas ──────────────
  test "la fête est servie une fois, puis ne revient plus" do
    allumer!
    entrer!(@attendue)

    post welcome_finish_path
    assert_redirected_to root_path
    follow_redirect!
    assert_match "welcome-celebration", @response.body

    get root_path
    assert_no_match "welcome-celebration", @response.body
  end

  private

  def allumer!(hub = @hub) = WelcomeScreen.store!(hub, true)

  def admin_du_hub
    @admin_du_hub ||= User.create!(email_address: "admin-wallonie@example.com", full_name: "Gaby Admin",
                                   password: SecureRandom.hex(16)).tap do |user|
      Membership.create!(user: user, hub: @hub, role: "admin")
    end
  end

  def creer_membre(hub, email, nom)
    User.create!(email_address: email, full_name: nom, password: SecureRandom.hex(16)).tap do |user|
      Membership.create!(user: user, hub: hub, role: "member")
    end
  end

  # Entrer par la porte, comme une vraie personne : c'est ce chemin-là qui pose
  # la session ET le hub courant. `sign_in_as` ne les poserait pas de la même
  # façon, et le banc mentirait sur ce que le parcours produit vraiment.
  def entrer!(person)
    post welcome_identify_path(person)
    post welcome_password_path, params: { password: "mot-de-passe-neuf", password_confirmation: "mot-de-passe-neuf" }
  end
end
