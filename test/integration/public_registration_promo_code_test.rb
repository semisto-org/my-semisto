require "test_helper"

# Academy (2026-10-07) — le code promo de bout en bout sur l'inscription publique :
# le champ n'apparaît que si un code vise l'activité, « Appliquer » le contrôle,
# la soumission applique la réduction au paiement, et un code refusé arrête tout.
class PublicRegistrationPromoCodeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Focus sur ton jardin-forêt", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @list = @list_rec.recordable
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Participation", price_cents: 98_000, deposit_cents: 20_000)).recordable
    @token = @list.ensure_registration_token!
    @promo = @hub.promo_codes.create!(code: "FOCUS790", discount_kind: "price", amount_cents: 79_000,
                                      activity_ids: [ @activity.id ], max_uses: 2)
  end

  def register(email:, code:, payment_type: "full")
    post public_registration_path(@token), params: { participant: {
      contact_name: "Ana Lopez", email: email, phone: "0470 12 34 56", terms: "1",
      participant_category_id: @cat.id, payment_type: payment_type, promo_code: code
    } }
  end

  def last_participant = @list_rec.children.where(recordable_type: "Participant").order(:id).last.recordable

  test "le champ « Code promo » n'apparaît que si un code actif vise l'activité" do
    get public_registration_path(@token)
    assert_select "[data-testid=promo-code] [data-testid=field-promo-code]"

    @promo.update!(active: false)
    get public_registration_path(@token)
    assert_select "[data-testid=promo-code]", false
  end

  test "« Appliquer » contrôle le code et rend la réduction ; un code inconnu est refusé" do
    get public_registration_promo_code_path(@token, code: " focus790 ")
    assert_response :success
    body = JSON.parse(response.body)
    assert body["valid"]
    assert_equal "price", body["kind"]
    assert_equal 79_000, body["amount_cents"]

    get public_registration_promo_code_path(@token, code: "NOPE")
    body = JSON.parse(response.body)
    assert_not body["valid"]
    assert_equal I18n.t("public.inscription.promo.refused.unknown"), body["message"]
  end

  test "paiement intégral : 980 € → 790 €, code et réduction retenus sur l'inscription" do
    register(email: "ana@example.com", code: "focus790")
    assert_redirected_to public_registration_confirmation_path(@token)

    pa = last_participant
    assert_equal @promo, pa.promo_code
    assert_equal 19_000, pa.discount_cents
    assert_equal 79_000, pa.expected_cents
    assert_equal 79_000, pa.payments.last.amount_cents
  end

  test "acompte : l'acompte ne bouge pas, c'est le solde qui baisse" do
    register(email: "ana@example.com", code: "FOCUS790", payment_type: "deposit")
    pa = last_participant
    assert_equal 20_000, pa.payments.last.amount_cents
    assert_equal 79_000, pa.expected_cents
  end

  test "un code refusé arrête l'inscription au lieu de faire payer le plein tarif" do
    other = Project.create!(hub: @hub, name: "Autre", kind: "academy", creator: @user)
    @promo.update!(activity_ids: [ other.id ])

    assert_no_difference -> { Participant.count } do
      register(email: "ana@example.com", code: "FOCUS790")
    end
    assert_response :unprocessable_entity
    assert_match CGI.escapeHTML(I18n.t("public.inscription.promo.refused.not_for_activity")), response.body
  end

  test "le plafond d'utilisations est tenu" do
    register(email: "a@example.com", code: "FOCUS790")
    register(email: "b@example.com", code: "FOCUS790")
    assert_no_difference -> { Participant.count } do
      register(email: "c@example.com", code: "FOCUS790")
    end
    assert_match CGI.escapeHTML(I18n.t("public.inscription.promo.refused.exhausted")), response.body
  end

  test "sans code, rien ne change" do
    register(email: "ana@example.com", code: "")
    pa = last_participant
    assert_nil pa.promo_code
    assert_equal 98_000, pa.payments.last.amount_cents
  end
end
