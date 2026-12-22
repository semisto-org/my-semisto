require "test_helper"

# Academio — page de paiement en ligne (non authentifiée), tokenisée par le Payment.
# Même flux que le formulaire d'inscription : choix du mode (Bancontact, carte,
# virement) → Stripe Checkout. Stripe est MOQUÉ (aucun appel réseau réel).
class PublicPaymentTest < ActionDispatch::IntegrationTest
  # Simule des clés Stripe présentes le temps du bloc (→ Stripe.configured? == true).
  def with_stripe_configured
    ENV["STRIPE_SECRET_KEY"] = "sk_test_x"
    ENV["STRIPE_PUBLISHABLE_KEY"] = "pk_test_x"
    yield
  ensure
    ENV.delete("STRIPE_SECRET_KEY")
    ENV.delete("STRIPE_PUBLISHABLE_KEY")
  end

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Initiation forêt-jardin", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Alice", email: "alice@example.com")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "manual"), title: "Alice").recordable
    @payment = @participant.payments.create!(amount_cents: 12000, status: "pending", kind: "full")
  end

  test "un jeton inconnu → 404" do
    get public_payment_path("nexistepas")
    assert_response :not_found
  end

  test "la page affiche l'activité et le montant à régler" do
    get public_payment_path(@payment.pay_token)
    assert_response :success
    assert_select "[data-testid=payment-page]"
    assert_match "Initiation forêt-jardin", response.body
    assert_match "120,00 €", response.body
  end

  test "Stripe non configuré → message « bientôt disponible », pas de formulaire" do
    get public_payment_path(@payment.pay_token) # ENV vide → non configuré
    assert_response :success
    assert_select "[data-testid=payment-soon]"
    assert_select "[data-testid=payment-form]", false
  end

  test "Stripe configuré → les 3 modes de paiement sont proposés (Checkout)" do
    with_stripe_configured do
      get public_payment_path(@payment.pay_token)
    end
    assert_response :success
    assert_select "[data-testid=payment-form]"
    assert_select "[data-testid=method-bancontact]"
    assert_select "[data-testid=method-card]"
    assert_select "[data-testid=method-transfer]"
    assert_no_match "js.stripe.com", response.body # plus de Payment Element
  end

  test "un paiement déjà réglé affiche l'état payé" do
    @payment.update!(status: "paid", paid_at: Time.current)
    get public_payment_path(@payment.pay_token)
    assert_response :success
    assert_select "[data-testid=payment-paid]"
  end

  # ── Cotisation réglée : la page ferme la boucle (échéance + My Semisto) ──────
  # Le membre vient de payer : il doit lire sur la page MÊME jusqu'à quand il est en
  # ordre et par quelle adresse ouvrir le portail — sans attendre l'email.
  def paid_membership_fee(ends_on: Date.new(2026, 12, 31))
    enrollment = member_enrollments(:one_wallonie)
    fee = MembershipFee.create!(hub: @hub, member_enrollment: enrollment, structure: structures(:semisto_asbl),
      starts_on: Date.new(2026, 1, 1), ends_on: ends_on, amount_cents: 4200, source: "paid_online", status: "paid")
    Payment.create!(payable: fee, amount_cents: 4200, status: "paid", kind: "full", paid_at: Time.current)
  end

  test "cotisation payée : la page annonce jusqu'à quand l'adhésion est en ordre" do
    payment = paid_membership_fee
    get public_payment_path(payment.pay_token)
    assert_response :success
    assert_select "[data-testid=payment-membership-through]" do
      assert_select "*", text: /Semisto ASBL/         # la structure à laquelle on cotise
      assert_select "*", text: /est en ordre jusqu'au/
      assert_select "strong", text: "31 décembre 2026"
    end
  end

  test "cotisation payée : la date affichée est celle de l'adhésion (paid_through), pas seulement cette cotisation" do
    # Une cotisation ANTÉRIEURE déjà payée couvre plus loin → c'est elle qui fait foi,
    # exactement comme dans l'email de confirmation.
    enrollment = member_enrollments(:one_wallonie)
    MembershipFee.create!(hub: @hub, member_enrollment: enrollment, structure: structures(:semisto_asbl),
      starts_on: Date.new(2027, 1, 1), ends_on: Date.new(2027, 12, 31), amount_cents: 4200,
      source: "paid_manual", status: "paid")
    payment = paid_membership_fee
    get public_payment_path(payment.pay_token)
    assert_select "[data-testid=payment-membership-through] strong", text: "31 décembre 2027"
  end

  test "cotisation payée : lien My Semisto + adresse de connexion en clair (hors obfuscation Cloudflare)" do
    payment = paid_membership_fee
    get public_payment_path(payment.pay_token)
    assert_select "[data-testid=payment-my-semisto-link]"
    assert_select "[data-testid=payment-my-semisto] strong", text: members(:one_member).email
    assert_match "<!--email_off-->", response.body
    assert_match "<!--/email_off-->", response.body
  end

  test "cotisation payée : les confettis sont montés sur la carte de confirmation" do
    payment = paid_membership_fee
    get public_payment_path(payment.pay_token)
    assert_select "[data-testid=payment-paid][data-controller~=confetti]"
  end

  test "inscription Academy payée : confettis oui, bloc cotisation non" do
    @payment.update!(status: "paid", paid_at: Time.current)
    get public_payment_path(@payment.pay_token)
    assert_select "[data-testid=payment-paid][data-controller~=confetti]"
    assert_select "[data-testid=payment-membership-through]", false
    assert_select "[data-testid=payment-my-semisto]", false
  end

  test "retour de Stripe (from=stripe), paiement encore pending → « en traitement » + refresh" do
    with_stripe_configured do
      get public_payment_path(@payment.pay_token, from: "stripe")
    end
    assert_response :success
    assert_select "[data-testid=payment-processing]"
    assert_select "[data-testid=payment-form]", false
    assert_select "meta[http-equiv=refresh]"
    get public_payment_path(@payment.pay_token, from: "stripe", r: 12)
    assert_select "meta[http-equiv=refresh]", false
  end

  test "POST checkout : crée une session (moquée) et redirige vers Stripe" do
    fake = Struct.new(:id, :url).new("cs_pay_1", "https://checkout.stripe.com/c/pay/cs_pay_1")
    fake_customer = Struct.new(:id).new("cus_pay_1")
    captured = nil
    with_stripe_configured do
      stub_singleton(Stripe::Customer, :create, ->(_params) { fake_customer }) do
        stub_singleton(Stripe::Checkout::Session, :create, ->(params) { captured = params; fake }) do
          post public_payment_checkout_path(@payment.pay_token), params: { payment_method: "transfer" }
        end
      end
    end
    assert_redirected_to "https://checkout.stripe.com/c/pay/cs_pay_1"
    assert_equal [ "customer_balance" ], captured[:allowed_payment_method_types] # virement → SEPA
    assert_equal "cs_pay_1", @payment.reload.stripe_checkout_session_id
  end

  test "POST checkout : Stripe non configuré → retour sur la page avec alerte" do
    post public_payment_checkout_path(@payment.pay_token), params: { payment_method: "card" }
    assert_redirected_to public_payment_path(@payment.pay_token)
    assert_equal I18n.t("public.payment.error"), flash[:alert]
  end

  test "POST checkout : erreur Stripe → retour sur la page avec alerte" do
    boom = ->(_params) { raise Stripe::StripeError, "bank transfers not enabled" }
    with_stripe_configured do
      stub_singleton(Stripe::Customer, :create, boom) do
        stub_singleton(Stripe::Checkout::Session, :create, boom) do
          post public_payment_checkout_path(@payment.pay_token), params: { payment_method: "transfer" }
        end
      end
    end
    assert_redirected_to public_payment_path(@payment.pay_token)
    assert_equal I18n.t("public.payment.error"), flash[:alert]
  end

  test "POST checkout : paiement déjà payé → 404 (rien à créer)" do
    @payment.update!(status: "paid")
    with_stripe_configured do
      post public_payment_checkout_path(@payment.pay_token), params: { payment_method: "card" }
    end
    assert_response :not_found
  end

  # 2026-12-22 : un virement déjà validé chez Stripe : la page redonne l'IBAN et
  # la communication reçus, jamais un second virement.
  def transfer_session(status: "complete")
    Stripe::StripeObject.construct_from(
      id: "cs_virement", status: status, payment_status: "unpaid", payment_method_types: [ "customer_balance" ],
      payment_intent: {
        id: "pi_virement",
        next_action: { type: "display_bank_transfer_instructions", display_bank_transfer_instructions: {
          amount_remaining: 12000, reference: "REF-EXEMPLE", hosted_instructions_url: "https://payments.stripe.com/instructions/exemple",
          financial_addresses: [ { type: "iban", iban: { iban: "BE00000000000000", bic: "EXEMPLEXXX", account_holder_name: "Semisto ASBL", country: "FR" } } ]
        } }
      }
    )
  end

  test "virement validé chez Stripe, fonds attendus : l'IBAN et la communication, pas le choix du moyen" do
    @payment.update!(stripe_checkout_session_id: "cs_virement")
    with_stripe_configured do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(*_args, **_opts) { transfer_session }) do
        get public_payment_path(@payment.pay_token)
      end
    end
    assert_response :success
    assert_select "[data-testid=payment-transfer-pending]"
    assert_select "[data-testid=transfer-iban]", "BE00 0000 0000 0000"
    assert_select "[data-testid=transfer-reference]", "REF-EXEMPLE"
    assert_select "[data-testid=transfer-hosted][href=?]", "https://payments.stripe.com/instructions/exemple"
    assert_select "[data-testid=payment-form]", false
  end

  test "page Stripe jamais validée (expirée) : le choix du moyen revient" do
    @payment.update!(stripe_checkout_session_id: "cs_virement")
    with_stripe_configured do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(*_args, **_opts) { transfer_session(status: "expired") }) do
        get public_payment_path(@payment.pay_token)
      end
    end
    assert_select "[data-testid=payment-transfer-pending]", false
    assert_select "[data-testid=payment-form]"
  end

  test "Stripe injoignable : la page reste payable, sans planter" do
    @payment.update!(stripe_checkout_session_id: "cs_virement")
    with_stripe_configured do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(*_args, **_opts) { raise Stripe::APIConnectionError, "down" }) do
        get public_payment_path(@payment.pay_token)
      end
    end
    assert_response :success
    assert_select "[data-testid=payment-form]"
  end
end
