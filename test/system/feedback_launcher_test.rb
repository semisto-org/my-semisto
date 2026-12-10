require "application_system_test_case"

# « Feedback » — le geste complet, au navigateur.
#
# Décision Michael (2026-10-17) — le Builder est gelé : le bouton de l'en-tête
# ouvre un MESSAGE DIRECT avec Michael dans la Messagerie (`User.feedback_recipient`).
# Le banc juge ce qui compte désormais : qu'un clic mène à la conversation, et
# qu'à 390 px le bouton tienne dans l'en-tête sans débordement.
class FeedbackLauncherSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    hub = @user.memberships.order(:created_at, :id).first.hub
    @michael = User.create!(email_address: User::FEEDBACK_RECIPIENT_EMAIL, full_name: "Michael Brasseur", password: "secret-pass-123")
    hub.memberships.create!(user: @michael, role: "admin")
  end

  test "le clic ouvre la conversation avec Michael dans la Messagerie" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    # Sur grand écran, le cadre range le bouton en bas de sa barre (étape 8).
    assert_selector "[data-testid=cadre-feedback]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=cadre-feedback]"

    assert_current_path %r{\A/app/messagerie/direct/\d+\z}, wait: ATTENTE_SERVEUR
    conversation = PingConversation.order(:id).last
    assert_equal [ @michael, @user ].map(&:id).sort, conversation.participants.map(&:id).sort
  end

  test "à 390 px le bouton tient dans l'en-tête — aucun débordement horizontal" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    en_mobile do |largeur|
      assert_equal 390, largeur
      assert_selector "[data-testid=feedback-launcher]", wait: ATTENTE_SERVEUR
      defilement = page.evaluate_script("Math.ceil(document.documentElement.scrollWidth)")
      assert_operator defilement, :<=, largeur
    end
  end
end
