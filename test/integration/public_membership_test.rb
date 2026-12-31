require "test_helper"

# Adhésion en autonomie (2026-10-14) — la page publique /join/:hub. Stripe est
# MOQUÉ (aucun appel réseau réel).
class PublicMembershipTest < ActionDispatch::IntegrationTest
  def with_stripe_configured
    ENV["STRIPE_SECRET_KEY"] = "sk_test_x"
    ENV["STRIPE_PUBLISHABLE_KEY"] = "pk_test_x"
    yield
  ensure
    ENV.delete("STRIPE_SECRET_KEY")
    ENV.delete("STRIPE_PUBLISHABLE_KEY")
  end

  setup do
    @hub = hubs(:wallonie)
    MembershipFeeRate.where(hub: @hub).delete_all
    @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2000, valid_from: Date.new(2026, 1, 1))
  end

  def form(**overrides)
    { membership_application: { name: "Jeanne Dupont", email: "jeanne@example.com", level: "graine",
                                consent: "1", payment_method: "bancontact" }.merge(overrides) }
  end

  test "hub inconnu ou sans barème adhérent → 404 plat" do
    get public_membership_path("nexistepas")
    assert_response :not_found
    MembershipFeeRate.where(hub: @hub).delete_all
    get public_membership_path(@hub.slug)
    assert_response :not_found
  end

  test "la page propose les trois niveaux tirés du barème" do
    get public_membership_path(@hub.slug, niveau: "arbre")
    assert_response :success
    assert_select "[data-testid=membership-form]"
    assert_select "[data-testid=level-graine]", text: /20,00 €/
    assert_select "[data-testid=level-arbre]", text: /40,00 €/
    assert_select "[data-testid=level-foret]", text: /80,00 €/
    assert_select "[data-testid=level-arbre] input[checked]"
  end

  test "envoi : demande + paiement, puis Stripe Checkout au montant du barème" do
    fake = Struct.new(:id, :url).new("cs_adh_1", "https://checkout.stripe.com/c/pay/cs_adh_1")
    captured = nil
    with_stripe_configured do
      stub_singleton(Stripe::Checkout::Session, :create, ->(params) { captured = params; fake }) do
        post public_membership_path(@hub.slug), params: form(level: "foret", amount_cents: 1)
      end
    end
    assert_redirected_to "https://checkout.stripe.com/c/pay/cs_adh_1"
    assert_equal 8000, captured[:line_items].first[:price_data][:unit_amount], "le montant vient du barème, jamais du formulaire"
    assert_equal [ "bancontact" ], captured[:allowed_payment_method_types]
    assert_equal 0, MemberEnrollment.joins(:member).where(members: { email: "jeanne@example.com" }).count,
      "aucune adhésion avant le paiement"
  end

  test "re-soumettre reprend la demande en attente au lieu d'en ouvrir une seconde" do
    post public_membership_path(@hub.slug), params: form
    assert_difference -> { MembershipApplication.count } => 0, -> { Payment.count } => 0 do
      post public_membership_path(@hub.slug), params: form(level: "arbre", email: " Jeanne@Example.com ")
    end
    application = @hub.membership_applications.sole
    assert_equal [ "arbre", 4000, 4000 ], [ application.level, application.amount_cents, application.pending_payment.amount_cents ]
  end

  test "Stripe non configuré → la page de paiement de la demande (« bientôt »)" do
    post public_membership_path(@hub.slug), params: form
    payment = @hub.membership_applications.sole.pending_payment
    assert_redirected_to public_payment_path(payment.pay_token)
    follow_redirect!
    assert_select "[data-testid=payment-soon]"
    assert_match "Adhésion", response.body
  end

  test "consentement manquant → formulaire réaffiché, rien de créé" do
    assert_no_difference -> { MembershipApplication.count } do
      post public_membership_path(@hub.slug), params: form(consent: "0")
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=adhesion-errors]"
  end

  test "après paiement, la page /pay montre l'échéance et le lien vers My Semisto" do
    post public_membership_path(@hub.slug), params: form
    payment = @hub.membership_applications.sole.pending_payment
    payment.mark_paid!(payment_intent_id: "pi_adh_1")
    get public_payment_path(payment.pay_token)
    assert_select "[data-testid=payment-membership-through]"
    assert_select "[data-testid=payment-my-semisto-link]"
  end
end
