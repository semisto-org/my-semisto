require "application_system_test_case"

# Academio — paiement en ligne (Stripe) + paylink. Rendu + captures pour la PR.
# Stripe n'est pas configuré ici : la page de paiement montre le montant et l'état
# « bientôt disponible » (dégradation propre). Le paylink admin est capturé sur la
# page d'édition d'une inscription.
class AcademioStripePaylinkTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @activity = Project.create!(hub: @hub, name: "Initiation à la forêt-jardin", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Tarif plein", price_cents: 12000)).recordable
    contact = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Dubois", email: "camille@example.com")
    @recording = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, participant_category: @cat, status: "registered", source: "manual"),
      title: "Camille Dubois")
    @participant = @recording.recordable
    @payment = @participant.payments.create!(amount_cents: 12000, status: "pending", kind: "full")
  end

  test "la page de paiement publique se rend (montant + état)" do
    visit public_payment_path(@payment.pay_token)
    assert_selector "[data-testid=payment-page]"
    assert_text "120,00 €"
    screenshot_responsive("academio-paiement-page")
  end

  test "le paylink s'affiche sur la page d'édition d'une inscription" do
    sign_in_as @user
    visit edit_participant_path(@recording, ancienne: 1)
    assert_selector "[data-testid=paylink]"
    assert_selector "[data-testid=paylink-url]"
    assert_selector "[data-testid=paylink-send]"
    screenshot_fullpage("academio-paylink-admin")
  end
end
