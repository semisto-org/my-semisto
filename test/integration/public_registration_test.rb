require "test_helper"

# Academio — inscription publique (non authentifiée) à une activité de formation.
# Le formulaire crée un Contact + un Participant (source form) + les packs + un paiement
# en attente. Gate `registration_open?` : mode ouvert, activité non annulée,
# dernier jour pas encore passé. Aucune fuite (jeton dédié par liste).
class PublicRegistrationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Initiation forêt-jardin", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @list = @list_rec.recordable
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Adulte", price_cents: 12000, deposit_cents: 3000)).recordable
    @token = @list.ensure_registration_token!
  end

  test "le formulaire d'inscription s'affiche quand les inscriptions sont ouvertes" do
    get public_registration_path(@token)
    assert_response :success
    assert_select "[data-testid=registration-form]"
    assert_select "[data-testid=field-name]"
    assert_select "[data-testid=category-radio]"
    assert_match "Initiation forêt-jardin", response.body
    assert_match "Adulte", response.body
  end

  test "P6 — l'inscription publique n'ouvre PAS d'accès My Semisto (le gate est l'adhésion)" do
    assert_no_difference [ "Member.count", "MemberEnrollment.count" ] do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Alice Martin", email: "Alice@Example.com", phone: "0470 12 34 56", terms: "1",
        participant_category_id: @cat.id, payment_type: "full"
      } }
    end
    assert_redirected_to public_registration_confirmation_path(@token)

    # Epic #355 P6 : l'adhésion ASBL ne naît que de l'opt-in au 1er paiement (P4) —
    # s'inscrire seul ne crée ni Member ni adhésion.
    assert_nil Member.find_by(email: "alice@example.com"),
      "aucun Member résolu/créé par la seule inscription publique"
  end

  test "un jeton inconnu → 404" do
    get public_registration_path("nexistepas")
    assert_response :not_found
  end

  test "inscriptions fermées (mode invitation) → page fermée, pas de formulaire" do
    @activity.update!(registration_mode: "invite")
    get public_registration_path(@token)
    assert_response :success
    assert_select "[data-testid=inscription-closed]"
    assert_select "[data-testid=registration-form]", false
  end

  test "s'inscrire crée un contact, un participant (source form) et un paiement en attente" do
    assert_difference [ "Participant.count", "Contact.count" ], 1 do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Alice Martin", email: "Alice@Example.com", phone: "0470 12 34 56", terms: "1",
        departure_city: "Namur", departure_postal_code: "5000", departure_country: "BE",
        carpooling: "seeking", photo_consent: "1",
        participant_category_id: @cat.id, payment_type: "deposit"
      } }
    end
    assert_redirected_to public_registration_confirmation_path(@token)

    contact = @hub.contacts.people.find_by(email: "alice@example.com") # normalisé en minuscules
    assert_not_nil contact
    assert_equal "Alice", contact.first_name
    assert_equal "+32470123456", contact.phone # national « 0470 … » → format international

    participant = @list_rec.children.where(recordable_type: "Participant").last.recordable
    assert_equal "form", participant.source
    assert_equal @cat.id, participant.participant_category_id
    assert_equal "seeking", participant.carpooling
    assert participant.photo_consent

    payment = participant.payments.last
    assert_equal "pending", payment.status
    assert_equal 3000, payment.amount_cents # acompte de la catégorie
  end

  test "paiement intégral prend le prix de la catégorie" do
    post public_registration_path(@token), params: { participant: {
      contact_name: "Bob", email: "bob@example.com", phone: "0470 12 34 56", terms: "1",
      participant_category_id: @cat.id, payment_type: "full"
    } }
    participant = @list_rec.children.where(recordable_type: "Participant").last.recordable
    assert_equal 12000, participant.payments.last.amount_cents
  end

  test "nom ou e-mail manquant → refus, aucun participant créé" do
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: { contact_name: "", email: "" } }
    end
    assert_response :unprocessable_entity
  end

  test "un tarif complet est refusé" do
    @cat.update!(quota: 1)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: Participant.new(contact: @hub.contacts.create!(kind: "person", first_name: "X"), participant_category: @cat, status: "registered", source: "manual"))
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Trop tard", email: "late@example.com", phone: "0470 12 34 56", terms: "1",
        participant_category_id: @cat.id, payment_type: "full"
      } }
    end
    assert_response :unprocessable_entity
  end

  test "après inscription payante, la page de remerciement propose le paiement en ligne" do
    post public_registration_path(@token), params: { participant: {
      contact_name: "Alice Martin", email: "alice@example.com", phone: "0470 12 34 56", terms: "1",
      participant_category_id: @cat.id, payment_type: "full"
    } }
    assert_redirected_to public_registration_confirmation_path(@token)
    follow_redirect!
    assert_response :success
    assert_select "[data-testid=inscription-pay]"
    assert_select "[data-testid=inscription-pay-link]"
    # Paiement en attente → l'inscription est « enregistrée », PAS « confirmée ».
    assert_match CGI.escapeHTML(I18n.t("public.inscription.thanks_pending_title")), response.body
    assert_no_match CGI.escapeHTML(I18n.t("public.inscription.thanks_title")), response.body
  end

  test "échec de création de session Stripe → inscription enregistrée + alerte + lien payer" do
    boom = ->(_params) { raise Stripe::StripeError, "bank transfers not enabled" }
    stub_singleton(Stripe, :configured?, -> { true }) do
      stub_singleton(Stripe::Checkout::Session, :create, boom) do
        post public_registration_path(@token), params: { participant: {
          contact_name: "Vira Ment", email: "virement@example.com", phone: "0470 12 34 56", terms: "1",
          participant_category_id: @cat.id, payment_type: "full", payment_method: "transfer"
        } }
      end
    end
    assert_redirected_to public_registration_confirmation_path(@token)
    follow_redirect!
    assert_match CGI.escapeHTML(I18n.t("public.inscription.checkout_failed")), response.body
    assert_select "[data-testid=inscription-pay-link]"
  end

  test "les dates des sessions sont rappelées en tête du formulaire" do
    # Fixed 2026 dates: freeze the clock before them so the form is still open.
    travel_to Time.zone.local(2026, 9, 1, 8, 0) do
      Recording.compose!(bucket: @activity, creator: @user,
        recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 12, 9, 0), ends_at: Time.zone.local(2026, 9, 12, 17, 0)))
      Recording.compose!(bucket: @activity, creator: @user,
        recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 10, 3, 9, 30), all_day: true))
      get public_registration_path(@token)
      assert_response :success
      assert_select "[data-testid=activity-sessions]"
      assert_match CGI.escapeHTML(I18n.t("public.inscription.sessions_title")), response.body
      assert_match "12 septembre 2026", response.body
      assert_match "9h00", response.body
      assert_match "3 octobre 2026", response.body
    end
  end

  # ISC-1038 (#1161) — une séance ANNULÉE reste listée sur la page publique,
  # barrée, suivie de « (annulée) ». La retirer ferait croire au futur inscrit
  # qu'elle n'a jamais été prévue — or il l'a peut-être déjà notée.
  test "une session annulée reste listée, barrée, suivie de « (annulée) »" do
    travel_to Time.zone.local(2026, 9, 1, 8, 0) do
      Recording.compose!(bucket: @activity, creator: @user,
        recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 12, 9, 0)))
      cancelled = Recording.compose!(bucket: @activity, creator: @user,
        recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 10, 3, 9, 0)))
      cancelled.recordable.cancel!(@user)

      get public_registration_path(@token)
      assert_response :success
      assert_select "[data-testid=activity-session]", count: 2
      assert_select "[data-testid=session-cancelled]", count: 1
      assert_match "3 octobre 2026", response.body
    end
  end

  test "une seule session → « Date de l'activité »" do
    travel_to Time.zone.local(2026, 9, 1, 8, 0) do
      Recording.compose!(bucket: @activity, creator: @user,
        recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 12, 9, 0)))
      get public_registration_path(@token)
      assert_match CGI.escapeHTML(I18n.t("public.inscription.sessions_title_single")), response.body
    end
  end

  test "un téléphone déjà international est conservé tel quel" do
    post public_registration_path(@token), params: { participant: {
      contact_name: "Franz Intl", email: "franz@example.com", phone: "+33 6 12 34 56 78", terms: "1",
      participant_category_id: @cat.id, payment_type: "full"
    } }
    assert_equal "+33612345678", @hub.contacts.people.find_by(email: "franz@example.com").phone
  end

  test "le formulaire complet : téléphone+note, covoiturage, remarques, engagements, CGV, contact" do
    get public_registration_path(@token)
    assert_response :success
    assert_select "[data-testid=field-phone][required]"
    assert_match CGI.escapeHTML(I18n.t("public.inscription.phone_note")), response.body
    assert_select "[data-testid=carpooling]"
    assert_match CGI.escapeHTML(I18n.t("public.inscription.carpooling_intro")), response.body
    assert_match CGI.escapeHTML(I18n.t("public.inscription.carpooling_seeking_desc")), response.body
    assert_select "[data-testid=departure-fields][hidden]"
    assert_select "[data-testid=field-remarks]"
    assert_select "[data-testid=engagements]"
    assert_match CGI.escapeHTML(I18n.t("public.inscription.membership")), response.body
    assert_match CGI.escapeHTML(I18n.t("public.inscription.newsletter")), response.body
    assert_select "[data-testid=terms] input[type=checkbox][required]"
    assert_select "[data-testid=terms-link]"
    assert_select "[data-testid=privacy-link]"
    assert_select "[data-testid=terms-modal]"
    assert_select "[data-testid=privacy-modal]"
    assert_match CGI.escapeHTML(I18n.t("public.legal.terms.title")), response.body
    assert_match CGI.escapeHTML(I18n.t("public.legal.privacy.title")), response.body
    assert_select "[data-testid=contact-block]"
    assert_match "formations@semisto.org", response.body
    assert_match "+32 490 46 76 69", response.body
    assert_select "[data-testid=payment-method]" # masqué par défaut, activé par JS si Stripe
    assert_select "[data-testid=method-bancontact]"
    assert_select "[data-testid=method-card]"
    assert_select "[data-testid=method-transfer]"
  end

  test "téléphone manquant → refus" do
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Sans Tel", email: "sanstel@example.com", terms: "1",
        participant_category_id: @cat.id, payment_type: "full"
      } }
    end
    assert_response :unprocessable_entity
  end

  test "CGV non acceptées → refus" do
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Sans CGV", email: "sanscgv@example.com", phone: "0470 12 34 56",
        participant_category_id: @cat.id, payment_type: "full"
      } }
    end
    assert_response :unprocessable_entity
    assert_match CGI.escapeHTML(I18n.t("public.inscription.terms_required")), response.body
  end

  test "covoiturage cherché sans localité de départ → refus" do
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Co Voitureur", email: "covoit@example.com", phone: "0470 12 34 56", terms: "1",
        carpooling: "seeking", participant_category_id: @cat.id, payment_type: "full"
      } }
    end
    assert_response :unprocessable_entity
    assert_match CGI.escapeHTML(I18n.t("public.inscription.departure_required")), response.body
  end

  test "remarques, engagements et acceptation des CGV sont persistés" do
    post public_registration_path(@token), params: { participant: {
      contact_name: "Clara Petit", email: "clara@example.com", phone: "+32 470 12 34 56", terms: "1",
      remarks: "Allergie aux noix", membership_opt_in: "1", newsletter_opt_in: "0", photo_consent: "1",
      participant_category_id: @cat.id, payment_type: "full"
    } }
    assert_redirected_to public_registration_confirmation_path(@token)
    participant = @list_rec.children.where(recordable_type: "Participant").last.recordable
    assert_equal "Allergie aux noix", participant.remarks
    assert participant.membership_opt_in
    assert_not participant.newsletter_opt_in
    assert participant.photo_consent
    assert_not_nil participant.terms_accepted_at
    assert_equal Public::RegistrationsController::TERMS_VERSION, participant.form_data["terms_version"]
  end

  test "avec Stripe configuré, la soumission redirige vers Stripe Checkout" do
    fake_session = Struct.new(:id, :url).new("cs_test_123", "https://checkout.stripe.com/c/pay/cs_test_123")
    stub_singleton(Stripe, :configured?, -> { true }) do
      stub_singleton(Stripe::Checkout::Session, :create, ->(_params) { fake_session }) do
        post public_registration_path(@token), params: { participant: {
          contact_name: "Dora Paye", email: "dora@example.com", phone: "0470 12 34 56", terms: "1",
          participant_category_id: @cat.id, payment_type: "full", payment_method: "bancontact"
        } }
      end
    end
    assert_redirected_to "https://checkout.stripe.com/c/pay/cs_test_123"
    participant = @list_rec.children.where(recordable_type: "Participant").last.recordable
    assert_equal "cs_test_123", participant.payments.last.stripe_checkout_session_id
  end

  test "retour de Stripe Checkout : la page de remerciement affiche le paiement en traitement" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Eva", email: "eva@example.com")
    participant = Participant.create!(contact: contact, status: "registered", source: "form")
    payment = participant.payments.create!(amount_cents: 12000, status: "pending")

    get public_registration_confirmation_path(@token, payment: payment.pay_token, from: "stripe")
    assert_response :success
    assert_select "[data-testid=inscription-processing]"
    assert_select "[data-testid=inscription-pay-link]", false
    # La page se rafraîchit (webhook souvent postérieur au retour), 12 fois max.
    assert_select "meta[http-equiv=refresh]"
    get public_registration_confirmation_path(@token, payment: payment.pay_token, from: "stripe", r: 12)
    assert_select "meta[http-equiv=refresh]", false

    payment.mark_paid!
    get public_registration_confirmation_path(@token, payment: payment.pay_token, from: "stripe")
    assert_select "[data-testid=inscription-paid]"
  end

  # ── Étalement en self-service (2026-12-16) ──

  def installments_params(extra = {})
    { contact_name: "Iris Mensuel", email: "iris@exemple.org", phone: "0470 12 34 56", terms: "1",
      participant_category_id: @cat.id, payment_type: "installments", installments_count: "2",
      installments_commitment: "1", payment_method: "card" }.merge(extra)
  end

  test "le choix « en plusieurs fois » n'apparaît que si la session l'autorise et Stripe est prêt" do
    stub_singleton(Stripe, :configured?, -> { true }) do
      get public_registration_path(@token)
      assert_select "input[name='participant[payment_type]'][value=installments]", false
      @activity.update!(installments_allowed: true)
      get public_registration_path(@token)
      assert_select "input[name='participant[payment_type]'][value=installments]"
      assert_select "input[name='participant[installments_commitment]']"
    end
  end

  test "en plusieurs fois : l'échéancier naît, la première mensualité part chez Stripe avec la carte gardée" do
    @activity.update!(installments_allowed: true)
    seen = nil
    fake_session = Struct.new(:id, :url).new("cs_mensuel", "https://checkout.stripe.com/c/pay/cs_mensuel")
    stub_singleton(Stripe, :configured?, -> { true }) do
      stub_singleton(Stripe::Customer, :create, ->(*_a, **_k) { Struct.new(:id).new("cus_iris") }) do
        stub_singleton(Stripe::Checkout::Session, :create, ->(params, *_rest) { seen = params; fake_session }) do
          post public_registration_path(@token), params: { participant: installments_params }
        end
      end
    end
    assert_redirected_to "https://checkout.stripe.com/c/pay/cs_mensuel"
    participant = @list_rec.children.where(recordable_type: "Participant").last.recordable
    plan = participant.payment_plan
    assert plan.self_service?
    assert_not_nil plan.commitment_accepted_at
    assert_equal [ 6_000, 6_000 ], plan.payment_installments.map(&:amount_cents)
    assert_equal 6_000, seen[:line_items].sum { |l| l.dig(:price_data, :unit_amount).to_i * l[:quantity].to_i }
    assert_equal "off_session", seen.dig(:payment_intent_data, :setup_future_usage)
    assert_equal "cus_iris", seen[:customer]
    assert_equal "cus_iris", plan.reload.stripe_customer_id
  end

  test "en plusieurs fois par Bancontact, mandat SEPA refusé par Stripe : la mensualité se paie quand même, sans être enregistrée" do
    @activity.update!(installments_allowed: true)
    seen = []
    refusal = Stripe::InvalidRequestError.new("All types provided in `allowed_payment_method_types` are invalid.", "allowed_payment_method_types")
    create = lambda do |params, *_rest|
      seen << params
      raise refusal if params.dig(:payment_intent_data, :setup_future_usage)

      Struct.new(:id, :url).new("cs_sans_mandat", "https://checkout.stripe.com/c/pay/cs_sans_mandat")
    end
    stub_singleton(Stripe, :configured?, -> { true }) do
      stub_singleton(Stripe::Customer, :create, ->(*_a, **_k) { Struct.new(:id).new("cus_iris") }) do
        stub_singleton(Stripe::Checkout::Session, :create, create) do
          post public_registration_path(@token), params: { participant: installments_params(payment_method: "bancontact") }
        end
      end
    end

    assert_redirected_to "https://checkout.stripe.com/c/pay/cs_sans_mandat"
    assert_equal 2, seen.size
    assert_equal [ "bancontact" ], seen.last[:allowed_payment_method_types]
    assert seen.last.dig(:payment_intent_data, :metadata, :payment_id)
    plan = @list_rec.children.where(recordable_type: "Participant").last.recordable.payment_plan
    assert_not plan.auto_debit?
    mail = AcademyMailer.registration_confirmation(plan.participant)
    assert_includes mail.html_part.decoded, "te donne le lien pour payer"
    assert_not_includes mail.html_part.decoded, "seront prélevées automatiquement"
  end

  test "en plusieurs fois : une autre erreur de Stripe n'est pas réessayée" do
    @activity.update!(installments_allowed: true)
    calls = 0
    create = ->(*_a) { calls += 1; raise Stripe::InvalidRequestError.new("No such customer", "customer") }
    stub_singleton(Stripe, :configured?, -> { true }) do
      stub_singleton(Stripe::Customer, :create, ->(*_a, **_k) { Struct.new(:id).new("cus_iris") }) do
        stub_singleton(Stripe::Checkout::Session, :create, create) do
          post public_registration_path(@token), params: { participant: installments_params(payment_method: "bancontact") }
        end
      end
    end
    assert_equal 1, calls
    assert_redirected_to public_registration_confirmation_path(@token)
  end

  test "en plusieurs fois : se réinscrire ramène à la première mensualité due, pas à la dernière" do
    @activity.update!(installments_allowed: true)
    post public_registration_path(@token), params: { participant: installments_params }
    plan = @list_rec.children.where(recordable_type: "Participant").last.recordable.payment_plan
    post public_registration_path(@token), params: { participant: installments_params }
    assert_redirected_to public_payment_path(plan.first_due_installment.payment.pay_token)
  end

  test "en plusieurs fois sans l'engagement coché, ou quand la session ne l'autorise pas : refusé" do
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: installments_params }
    end
    assert_response :unprocessable_entity

    @activity.update!(installments_allowed: true)
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: installments_params(installments_commitment: "0") }
    end
    assert_response :unprocessable_entity
  end

  test "en plusieurs fois : trop de mensualités pour le montant, rien n'est créé" do
    @activity.update!(installments_allowed: true)
    assert_no_difference [ "Participant.count", "PaymentPlan.count" ] do
      post public_registration_path(@token), params: { participant: installments_params(installments_count: "3") }
    end
    assert_response :unprocessable_entity
  end

  # ── Packs multi-personnes (ex. Duo : 2 inscriptions pour un prix groupé) ──

  def create_duo_pack(price_cents: 20000, deposit_cents: 5000)
    pack = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: TrainingPack.new(name: "Duo", price_cents: price_cents, deposit_cents: deposit_cents)).recordable
    pack.training_pack_items.create!(participant_category: @cat, quantity: 2)
    pack
  end

  test "le pack affiche le nombre de personnes et le % de réduction" do
    create_duo_pack # 20000 vs 2 × 12000 → −17 %
    get public_registration_path(@token)
    assert_select "[data-testid=pack-radio]"
    assert_select "[data-testid=pack-discount]", text: /17/
    assert_match CGI.escapeHTML(I18n.t("public.inscription.pack_seats", count: 2)), response.body
    assert_select "[data-testid=companions-#{TrainingPack.last.id}]"
  end

  test "pack Duo : crée 2 participants (accompagnante nommée) et un paiement au prix du pack" do
    pack = create_duo_pack
    assert_difference "Participant.count", 2 do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Camille Dubois", email: "camille@example.com", phone: "0470 12 34 56", terms: "1",
        pricing: "pack-#{pack.id}", companion_names: [ "Marie Dupont" ], companion_emails: [ "marie@example.com" ],
        payment_type: "full"
      } }
    end
    assert_redirected_to public_registration_confirmation_path(@token)

    camille = Participant.joins(:contact).find_by(contacts: { first_name: "Camille" })
    marie = Participant.joins(:contact).find_by(contacts: { first_name: "Marie" })
    assert_equal @cat.id, camille.participant_category_id, "l'inscrit·e prend un siège du pack"
    assert_equal @cat.id, marie.participant_category_id, "l'accompagnante prend l'autre siège"
    assert_equal "camille@example.com", marie.form_data["companion_of"]
    assert_equal camille.carpooling, marie.carpooling

    assert_equal 20000, camille.payments.last.amount_cents, "prix du pack, pas 2 × tarif"
    assert_equal 1, camille.registration_packs.where(training_pack: pack).count
    assert marie.payments.none?, "un seul paiement, porté par l'inscrit·e principal·e"
  end

  test "pack Duo en acompte : le paiement prend l'acompte du pack" do
    pack = create_duo_pack
    post public_registration_path(@token), params: { participant: {
      contact_name: "Camille Dubois", email: "camille2@example.com", phone: "0470 12 34 56", terms: "1",
      pricing: "pack-#{pack.id}", companion_names: [ "Marie Dupont" ], payment_type: "deposit"
    } }
    camille = Participant.joins(:contact).find_by(contacts: { email: "camille2@example.com" })
    assert_equal 5000, camille.payments.last.amount_cents
  end

  test "pack Duo sans nom d'accompagnant·e → refus" do
    pack = create_duo_pack
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Solo Malgré Tout", email: "solo@example.com", phone: "0470 12 34 56", terms: "1",
        pricing: "pack-#{pack.id}", payment_type: "full"
      } }
    end
    assert_response :unprocessable_entity
    assert_match CGI.escapeHTML(I18n.t("public.inscription.companions_required")), response.body
  end

  test "pack Duo refusé quand il ne reste qu'une place au tarif regroupé" do
    pack = create_duo_pack
    @cat.update!(quota: 1)
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Trop Nombreux", email: "duo-plein@example.com", phone: "0470 12 34 56", terms: "1",
        pricing: "pack-#{pack.id}", companion_names: [ "Marie Dupont" ], payment_type: "full"
      } }
    end
    assert_response :unprocessable_entity
  end

  test "le choix unique via pricing=cat-<id> fonctionne comme l'ancien participant_category_id" do
    post public_registration_path(@token), params: { participant: {
      contact_name: "Radio Unifiée", email: "radio@example.com", phone: "0470 12 34 56", terms: "1",
      pricing: "cat-#{@cat.id}", payment_type: "full"
    } }
    participant = Participant.joins(:contact).find_by(contacts: { email: "radio@example.com" })
    assert_equal @cat.id, participant.participant_category_id
    assert_equal 12000, participant.payments.last.amount_cents
  end

  test "la page de l'outil Formation v1 mène à l'écran React, qui porte le lien d'inscription" do
    sign_in_as @user
    post switch_hub_path(@hub)
    get participant_list_path(@activity.training_root)
    assert_redirected_to "/app/academy/sessions/#{@activity.training_root.id}"
  end

  # 2026-11-04 : une séance de DEUX JOURS (immersion à Ketelbroek) n'affichait
  # que « Vendredi 21 mai 2027, 9h30 – 17h00 » : le futur inscrit croyait à une
  # seule journée. La page dit maintenant la plage complète.
  test "une séance sur plusieurs jours affiche du premier au dernier jour" do
    Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 5, 21, 9, 30), ends_at: Time.zone.local(2027, 5, 22, 17, 0)))

    get public_registration_path(@token)
    assert_response :success
    assert_select "[data-testid=activity-session]", text: /Du vendredi 21 mai à 9h30 au samedi 22 mai 2027 à 17h\b/
  end

  test "une séance d'un seul jour garde « Vendredi 21 mai 2027, 9h30 – 17h00 »" do
    Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 5, 21, 9, 30), ends_at: Time.zone.local(2027, 5, 21, 17, 0)))

    get public_registration_path(@token)
    assert_select "[data-testid=activity-session]", text: /Vendredi 21 mai 2027, 9h30 – 17h00/
  end

  test "une séance à cheval sur deux années garde l'année des deux côtés" do
    Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 12, 31, 14, 0), ends_at: Time.zone.local(2028, 1, 1, 12, 15)))

    get public_registration_path(@token)
    assert_select "[data-testid=activity-session]", text: /Du vendredi 31 décembre 2027 à 14h au samedi 1 janvier 2028 à 12h15/
  end

  # 2026-11-27 (Michael) — session pleine : « Complet, plus de places » d'entrée,
  # sans formulaire, et le serveur refuse aussi.
  def enroll_someone!(status: "registered", category: @cat)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: Participant.new(contact: @hub.contacts.create!(kind: "person", first_name: "Inscrit #{SecureRandom.hex(3)}"),
        participant_category: category, status: status, source: "manual"))
  end

  test "session pleine (places de la session atteintes) : page Complet, aucun formulaire" do
    @activity.update!(max_participants: 2)
    2.times { enroll_someone! }
    get public_registration_path(@token)
    assert_response :success
    assert_select "[data-testid=inscription-full]"
    assert_select "[data-testid=registration-form]", false
    assert_match "Complet, plus de places", response.body
  end

  test "session SURbookée (10 / 9) : toujours Complet" do
    @activity.update!(max_participants: 1)
    2.times { enroll_someone! }
    get public_registration_path(@token)
    assert_select "[data-testid=inscription-full]"
  end

  test "session pleine : le serveur refuse une inscription envoyée quand même" do
    @activity.update!(max_participants: 1)
    enroll_someone!
    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Trop tard", email: "late@example.com", phone: "0470 12 34 56", terms: "1",
        participant_category_id: @cat.id, payment_type: "full"
      } }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=inscription-full]"
  end

  test "une inscription annulée ou à la corbeille libère sa place" do
    @activity.update!(max_participants: 2)
    enroll_someone!(status: "cancelled")
    enroll_someone!.trash!
    enroll_someone!
    get public_registration_path(@token)
    assert_select "[data-testid=registration-form]"
    assert_select "[data-testid=seats-left-banner]", text: /Plus qu'une place disponible/
  end

  test "les places de la session comptent les inscriptions non payées" do
    @activity.update!(max_participants: 1)
    p = enroll_someone!.recordable
    p.update_columns(created_at: 3.days.ago)
    get public_registration_path(@token)
    assert_select "[data-testid=inscription-full]"
  end

  test "sans places déclarées ni quota, le formulaire reste ouvert" do
    5.times { enroll_someone! }
    get public_registration_path(@token)
    assert_select "[data-testid=registration-form]"
    assert_select "[data-testid=seats-left-banner]", false
  end

  test "le seul tarif est complet : page Complet" do
    @cat.update!(quota: 1)
    enroll_someone!
    get public_registration_path(@token)
    assert_select "[data-testid=inscription-full]"
  end

  test "des séances passées ferment le formulaire, même en mode ouvert" do
    class_session!(Date.new(2025, 3, 3), Date.new(2025, 3, 7))

    get public_registration_path(@token)
    assert_response :success
    assert_select "[data-testid=inscription-closed]"
    assert_select "[data-testid=registration-form]", false
    assert_match CGI.escapeHTML(I18n.t("public.inscription.closed_past_body")), response.body

    assert_no_difference "Participant.count" do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Trop tard", email: "tard@example.com", phone: "0470 12 34 56", terms: "1",
        participant_category_id: @cat.id, payment_type: "full"
      } }
    end
    assert_response :success
    assert_select "[data-testid=inscription-closed]"
  end

  test "une séance en cours ou à venir laisse s'inscrire" do
    class_session!(Date.current - 1, Date.current + 2)
    get public_registration_path(@token)
    assert_select "[data-testid=registration-form]"

    assert_difference "Participant.count", 1 do
      post public_registration_path(@token), params: { participant: {
        contact_name: "Aline Future", email: "aline@example.com", phone: "0470 12 34 56", terms: "1",
        participant_category_id: @cat.id, payment_type: "full"
      } }
    end
    assert_redirected_to public_registration_confirmation_path(@token)
  end

  def class_session!(start, finish = start)
    Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: start.in_time_zone.change(hour: 9), ends_at: finish.in_time_zone.change(hour: 17)))
  end
end
