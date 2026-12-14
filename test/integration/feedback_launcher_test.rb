require "test_helper"

# « Feedback » — le déclencheur du shell, et ce qu'il ouvre.
#
# Décision Michael (2026-10-17) — le Builder est gelé : le bouton ouvre un
# MESSAGE DIRECT avec Michael dans la Messagerie (`User.feedback_recipient`).
# Ce qui reste, depuis ISC-1140 :
#
#   · le déclencheur est là sur les shells connectés, lentilles comprises ;
#   · il est ABSENT des écrans publics et de My Semisto (outil interne) ;
#   · AUCUNE page du shell ne contient `tally.so` (décision D9).
class FeedbackLauncherTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michaël Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "contacto", hub: @hub)
    @michael = User.create!(email_address: User::FEEDBACK_RECIPIENT_EMAIL, full_name: "Michael Brasseur", password: "secret-pass-123")
    @hub.memberships.create!(user: @michael, role: "admin")
  end

  test "le déclencheur « Feedback » est dans le shell d'une page connectée" do
    sign_in_as @user
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=feedback-launcher]", text: /Feedback/
    assert_select "[data-testid=feedback-launcher][title=?]", "Écrire à Michael pour signaler un bug ou demander une amélioration"
  end

  test "Michael ne voit pas le bouton : il s'écrirait à lui-même" do
    sign_in_as @michael
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=feedback-launcher]", false
  end

  test "sans destinataire, pas de bouton" do
    @michael.update!(email_address: "autre@exemple.org")
    sign_in_as @user
    get root_path(ancienne: 1)
    assert_select "[data-testid=feedback-launcher]", false
  end

  # ── LA DÉCISION D9, VÉRIFIABLE ──────────────────────────────────────────────
  test "AUCUNE page du shell ne parle à tally.so" do
    sign_in_as @user
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "lea@exemple.org")
    [ root_path(ancienne: 1), edit_contacto_contact_path(contact, ancienne: 1), builder_root_path, new_builder_request_path ].each do |chemin|
      get chemin
      follow_redirect! while response.redirect?
      assert_response :success, chemin
      assert_not_includes response.body, "tally.so", "#{chemin} appelle encore un tiers"
      assert_not_includes response.body, "ODMeYY", "#{chemin} porte encore l'identifiant du formulaire Tally"
    end
  end

  test "le déclencheur suit sur les autres shells connectés (lentilles comprises)" do
    sign_in_as @user
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "lea@exemple.org")
    get edit_contacto_contact_path(contact, ancienne: 1) # une page de lentille encore rendue par la v1
    assert_response :success
    assert_select "[data-testid=feedback-launcher]"
  end

  # ── LE PÉRIMÈTRE : outil INTERNE ──────────────────────────────────────────
  # Un écran public n'a pas de session, et My Semisto est le portail des
  # membres : ni l'un ni l'autre ne porte cet outil.

  test "aucun déclencheur sur un écran public" do
    get new_session_path
    assert_response :success
    assert_select "[data-testid=feedback-launcher]", false
  end

  test "aucun déclencheur dans My Semisto" do
    sign_in_as @user
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@user.member) }
    get "/my/profile", params: { ancienne: 1 } # l'accueil renvoie vers l'app : une page v1 du portail encore servie
    assert_response :success
    assert_select "[data-testid=feedback-launcher]", false
  end
end
