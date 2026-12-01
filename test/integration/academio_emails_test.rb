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
    post public_inscription_path(@token), params: { participant: {
      contact_name: "Nouvel Inscrit", email: email, phone: "0470 12 34 56", terms: "1", payment_type: "full"
    } }
  end

  test "s'inscrire envoie un email de confirmation quand le type l'active (défaut)" do
    assert_enqueued_emails 1 do
      register
    end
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

  test "les cases d'emails du type se règlent depuis l'écran gabarit" do
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    get edit_academio_type_path(@type)
    assert_response :success
    assert_select "[data-testid=tt-emails]"
    assert_select "[data-testid=email-confirmation]"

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
