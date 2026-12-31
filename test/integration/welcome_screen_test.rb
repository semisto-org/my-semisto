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
    @other_hub = hubs(:catalunya)
    @admin = users(:one)
    @expected = create_member(@hub, "attendue@example.com", "Alice Attendue")
  end

  # ── ISC-918 — L'écran n'existe que sur décision ────────────────────────────
  test "éteint, /welcome rend 404 et n'annonce rien" do
    get "/welcome"
    assert_response :not_found
  end

  test "allumé, /welcome répond sans authentification" do
    turn_on!
    get "/welcome"
    assert_response :success
    assert_match @expected.display_name, @response.body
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
    member = create_member(@hub, "simple@example.com", "Fred Simple")
    sign_in_as member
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
    turn_on!
    already = create_member(@hub, "deja@example.com", "Bob Déjà")
    already.sessions.create!

    get "/welcome"
    assert_response :success
    assert_no_match already.display_name, @response.body
    assert_match @expected.display_name, @response.body
  end

  test "last_seen_at seul suffit à sortir de la liste" do
    turn_on!
    seen = create_member(@hub, "vu@example.com", "Carla Vue")
    seen.update_column(:last_seen_at, Time.current)

    get "/welcome"
    assert_no_match seen.display_name, @response.body
  end

  test "Nova et les comptes techniques n'apparaissent jamais" do
    turn_on!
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
    turn_on!
    elsewhere = create_member(@other_hub, "ailleurs@example.com", "Dora Ailleurs")

    get "/welcome"
    assert_no_match elsewhere.display_name, @response.body
  end

  # ── ISC-920 — Un écran de confirmation entre le clic et le mot de passe ────
  test "le formulaire de mot de passe est inatteignable sans la confirmation" do
    turn_on!
    get welcome_password_path
    assert_response :not_found
  end

  test "la confirmation montre le nom, l'email, et ouvre le formulaire" do
    turn_on!
    get welcome_confirm_path(@expected)
    assert_response :success
    assert_match @expected.email_address, @response.body

    post welcome_identify_path(@expected)
    assert_redirected_to welcome_password_path
    get welcome_password_path
    assert_response :success
  end

  test "une personne hors liste n'est pas joignable par la confirmation" do
    turn_on!
    @admin.sessions.create!
    get welcome_confirm_path(@admin)
    assert_response :not_found
  end

  # ── ISC-921 — Poser son mot de passe ouvre la session ─────────────────────
  test "poser son mot de passe connecte et fait sortir de la liste" do
    turn_on!
    post welcome_identify_path(@expected)
    post welcome_password_path, params: { password: "chouette-mot-de-passe", password_confirmation: "chouette-mot-de-passe" }
    assert_redirected_to "/app/welcome"

    assert @expected.reload.authenticate("chouette-mot-de-passe"), "le mot de passe posé doit être celui du compte"
    assert @expected.last_seen_at.present?, "ISC-921 — last_seen_at est posé dans la requête qui valide"

    # Elle a quitté la liste : c'est ce qui referme la fenêtre toute seule.
    assert_not WelcomeScreen.pending(@hub).exists?(id: @expected.id)

    # Et la session est bien ouverte : l'API de la visite répond, et les
    # anciennes adresses de la visite mènent à l'écran React.
    get "/api/v1/my/welcome"
    assert_response :success
    get welcome_projects_path
    assert_redirected_to "/app/welcome"
    get welcome_discover_path("nova")
    assert_redirected_to "/app/welcome"
  end

  test "une confirmation qui ne concorde pas ne pose rien" do
    turn_on!
    post welcome_identify_path(@expected)
    post welcome_password_path, params: { password: "un-mot-de-passe", password_confirmation: "un-autre" }
    assert_response :unprocessable_entity
    assert WelcomeScreen.pending(@hub).exists?(id: @expected.id), "elle reste en attente"
  end

  private

  def turn_on!(hub = @hub) = WelcomeScreen.store!(hub, true)

  def admin_du_hub
    @hub_admin ||= User.create!(email_address: "admin-wallonie@example.com", full_name: "Gaby Admin",
                                   password: SecureRandom.hex(16)).tap do |user|
      Membership.create!(user: user, hub: @hub, role: "admin")
    end
  end

  def create_member(hub, email, name)
    User.create!(email_address: email, full_name: name, password: SecureRandom.hex(16)).tap do |user|
      Membership.create!(user: user, hub: hub, role: "member")
    end
  end

  # Entrer par la porte, comme une vraie personne : c'est ce chemin-là qui pose
  # la session ET le hub courant. `sign_in_as` ne les poserait pas de la même
  # façon, et le banc mentirait sur ce que le parcours produit vraiment.
  def enter!(person)
    post welcome_identify_path(person)
    post welcome_password_path, params: { password: "mot-de-passe-neuf", password_confirmation: "mot-de-passe-neuf" }
  end
end
