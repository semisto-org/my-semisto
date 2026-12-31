require "test_helper"

# Academio (emails automatiques) — l'inscription publique déclenche l'email de
# confirmation, sauf si le TYPE d'activité le désactive. Idempotence + config par type.
class AcademioEmailsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @type = @hub.training_types.create!(name: "Stage")
    @activity = Project.create!(hub: @hub, name: "Formation emails", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user, training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @token = @list_rec.recordable.ensure_registration_token!
  end

  def register(email: "new@example.com")
    post public_registration_path(@token), params: { participant: {
      contact_name: "Nouvel Inscrit", email: email, phone: "0470 12 34 56", terms: "1", payment_type: "full"
    } }
  end

  test "s'inscrire envoie un email de confirmation quand le type l'active (défaut)" do
    assert_enqueued_emails 1 do
      register
    end
  end

  # 2026-12-24 : la confirmation attend le paiement par carte ou Bancontact.
  def register_paying(method, email:)
    category = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Adulte", price_cents: 5000)).recordable
    ENV["STRIPE_SECRET_KEY"] = "sk_test_x"
    ENV["STRIPE_PUBLISHABLE_KEY"] = "pk_test_x"
    session = Struct.new(:id, :url).new("cs_test_1", "https://checkout.stripe.com/c/pay/cs_test_1")
    original = Payment.instance_method(:start_checkout!)
    Payment.define_method(:start_checkout!) { |**| session }
    post public_registration_path(@token), params: { participant: {
      contact_name: "Nouvel Inscrit", email: email, phone: "0470 12 34 56", terms: "1",
      payment_type: "full", payment_method: method, pricing: "cat-#{category.id}"
    } }
    assert_redirected_to session.url
    @list_rec.children.where(recordable_type: "Participant").last.recordable
  ensure
    Payment.define_method(:start_checkout!, original) if original
    ENV.delete("STRIPE_SECRET_KEY")
    ENV.delete("STRIPE_PUBLISHABLE_KEY")
  end

  def confirmations(participant) = AcademyEmailDelivery.where(participant: participant, kind: "confirmation")

  test "carte : la confirmation part une fois le paiement arrivé, une seule fois" do
    participant = nil
    assert_no_enqueued_emails { participant = register_paying("card", email: "carte@exemple.org") }
    assert_enqueued_with job: RegistrationConfirmationJob, args: [ participant.id ]
    assert_empty confirmations(participant)

    assert_enqueued_email_with AcademyMailer, :registration_confirmation, args: [ participant ] do
      participant.payments.sole.mark_paid!
    end
    assert_no_enqueued_emails { RegistrationConfirmationJob.perform_now(participant.id) }
    assert_equal 1, confirmations(participant).count
  end

  test "carte abandonnée : la confirmation part quand même après le délai" do
    participant = register_paying("bancontact", email: "abandon@exemple.org")
    assert_enqueued_emails(1) { RegistrationConfirmationJob.perform_now(participant.id) }
    assert_no_enqueued_emails { participant.payments.sole.mark_paid! }
  end

  test "virement : la confirmation, qui redonne l'IBAN, part sans attendre" do
    assert_enqueued_emails(1) { register_paying("transfer", email: "virement@exemple.org") }
  end

  test "un paiement tardif ou une inscription manuelle n'envoie pas de confirmation" do
    participant = register_paying("card", email: "tard@exemple.org")
    participant.update_columns(created_at: 2.months.ago)
    assert_no_enqueued_emails { participant.payments.sole.mark_paid! }

    manual = register_paying("card", email: "manuel@exemple.org")
    manual.update_columns(source: "manual")
    assert_no_enqueued_emails { manual.payments.sole.mark_paid! }
  end

  test "le type peut désactiver la confirmation" do
    @type.update!(email_settings: { "confirmation" => "0" })
    assert_no_enqueued_emails do
      register(email: "off@example.com")
    end
  end

  test "réglages par défaut : reminder/balance/feedback activés, désactivables" do
    assert @type.email_enabled?("confirmation")
    assert @type.email_enabled?("reminder")
    @type.update!(email_settings: { "reminder" => "0" })
    assert_not @type.reload.email_enabled?("reminder")
    assert @type.email_enabled?("feedback") # les autres restent activés
  end

  test "record_once! empêche un second envoi de confirmation" do
    register(email: "once@example.com")
    participant = @list_rec.children.where(recordable_type: "Participant").last.recordable
    assert_not AcademyEmailDelivery.record_once!(participant: participant, kind: "confirmation")
  end

  # Les cases se lisent sur la fiche React (api_my_academy_types_test : `emails`) ; l'écriture v1 reste servie.
  test "les cases d'emails du type se règlent par l'écriture du gabarit" do
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    patch academio_type_path(@type), params: { training_type: {
      name: @type.name, email_settings: { confirmation: "1", reminder: "0", balance: "1", feedback: "0" }
    } }
    @type.reload
    assert @type.email_enabled?("confirmation")
    assert_not @type.email_enabled?("reminder")
    assert @type.email_enabled?("balance")
    assert_not @type.email_enabled?("feedback")
  end
end
