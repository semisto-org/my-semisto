require "test_helper"

# Étalement en self-service (2026-12-16) : les e-mails du prélèvement
# automatique, du reçu de mensualité et de l'alerte à la coordination.
class AcademyInstallmentsSelfServiceMailerTest < ActionMailer::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    activity = Project.create!(hub: @hub, name: "Focus sur mon jardin", kind: "academy", creator: @user)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Nina", last_name: "Exemple", email: "nina@exemple.org")
    @participant = Recording.compose!(bucket: activity, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    @plan = PaymentPlan.define_self_service!(@participant, count: 3, amount_cents: 45_000, start: Date.new(2026, 12, 16))
    @plan.update!(stripe_customer_id: "cus_x", stripe_payment_method_id: "pm_x", stripe_payment_method_type: "card",
                  payment_method_label: "Visa •••• 4242")
    @second = @plan.payment_installments.second
  end

  def text(mail) = mail.text_part.body.decoded

  test "7 jours avant : le prélèvement est annoncé, avec le moyen de paiement" do
    mail = AcademyMailer.installment_reminder(@second, "debit_upcoming")
    assert_equal [ "nina@exemple.org" ], mail.to
    assert_match "Visa •••• 4242", text(mail)
    assert_match "150", mail.subject
    assert_no_match(/—/, text(mail))
  end

  test "prélèvement refusé : un lien pour payer soi-même" do
    mail = AcademyMailer.installment_reminder(@second, "debit_failed")
    assert_match %r{/pay/}, text(mail)
    mail = AcademyMailer.installment_reminder(@second, "debit_failed_again")
    assert_match %r{/pay/}, text(mail)
  end

  test "le reçu d'une mensualité dit ce qui est payé et la suivante" do
    @plan.payment_installments.first.payment.mark_paid!
    @second.payment.mark_paid!
    mail = AcademyMailer.installment_receipt(@second.reload)
    assert_equal [ "nina@exemple.org" ], mail.to
    assert_match "300", text(mail)
  end

  test "l'alerte à la coordination nomme la personne et donne le lien de la session" do
    mail = AcademyMailer.installment_alert(@second)
    assert_equal [ AcademyMailer::ACADEMY_INBOX ], mail.to
    assert_match "Nina", mail.subject
    assert_match "/sessions/", text(mail)
  end

  test "confirmation, première mensualité payée : rien à payer maintenant, le calendrier seul" do
    travel_to Date.new(2026, 12, 16) do
      @plan.payment_installments.first.payment.mark_paid!
      mail = with_stripe { AcademyMailer.registration_confirmation(@participant.reload).message }
      assert_match(/Mensualité 1 sur 3.*payée/, text(mail))
      assert_match "Visa •••• 4242", text(mail)
      assert_no_match "Reste à régler", text(mail)
      [ mail.text_part, mail.html_part ].each { |part| assert_no_match %r{/pay/}, part.body.decoded }
    end
  end

  test "confirmation, première mensualité impayée : on ne réclame qu'elle, avec son lien" do
    travel_to Date.new(2026, 12, 16) do
      mail = with_stripe { AcademyMailer.registration_confirmation(@participant.reload).message }
      assert_match "Reste à régler : 150", text(mail)
      assert_equal [ @plan.payment_installments.first.payment.pay_token ], text(mail).scan(%r{/pay/([\w-]+)}).flatten
    end
  end

  private

  def with_stripe
    ENV["STRIPE_SECRET_KEY"] = "sk_test_x"
    ENV["STRIPE_PUBLISHABLE_KEY"] = "pk_test_x"
    yield
  ensure
    ENV.delete("STRIPE_SECRET_KEY")
    ENV.delete("STRIPE_PUBLISHABLE_KEY")
  end
end
