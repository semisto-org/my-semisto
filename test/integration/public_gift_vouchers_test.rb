require "test_helper"

# 2026-12-09, offrir une activité Semisto Academy : la page publique
# /gift-vouchers/:hub, et le bon utilisé à l'inscription comme place PAYÉE.
class PublicGiftVouchersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @type = @hub.training_types.create!(name: "Semisto Experience")
    @kind = @hub.gift_voucher_kinds.create!(name: "Semisto Experience", training_type: @type, price_cents: 5_000, duo_price_cents: 9_000, vat_rate: "21",
                                            description: "Une journée au choix")
  end

  def form(**overrides)
    { gift_voucher: { gift_voucher_kind_id: @kind.id, places: "2", illustration: "printemps", message: "Bon anniversaire",
                      recipient_name: "Tom", recipient_email: "tom@exemple.org", delivery: "now",
                      buyer_name: "Léa Fictive", buyer_email: "lea@exemple.org" }.merge(overrides) }
  end

  test "hub inconnu ou sans bon en vente : 404 plat" do
    get public_gift_vouchers_path("nexistepas")
    assert_response :not_found
    @kind.update!(active: false)
    get public_gift_vouchers_path(@hub.slug)
    assert_response :not_found
  end

  test "la page propose les bons actifs à leur prix" do
    get public_gift_vouchers_path(@hub.slug)
    assert_response :success
    assert_select "[data-testid=kind-#{@kind.id}]", text: /50,00 €/
    assert_select "[data-testid=illustration-printemps]"
  end

  test "commander : bon en attente au prix du type (jamais du formulaire), puis page de paiement" do
    assert_difference -> { GiftVoucher.count } => 1, -> { Payment.count } => 1 do
      post public_gift_vouchers_path(@hub.slug), params: form(amount_cents: 1)
    end
    voucher = GiftVoucher.last
    assert_equal 9_000, voucher.amount_cents
    assert_redirected_to public_payment_path(voucher.pending_payment.pay_token)

    get public_payment_path(voucher.pending_payment.pay_token)
    assert_response :success
    assert_match "Bon-cadeau Semisto Experience, 2 places", response.body
  end

  test "un champ manquant rend le formulaire avec l'erreur" do
    assert_no_difference -> { GiftVoucher.count } do
      post public_gift_vouchers_path(@hub.slug), params: form(recipient_email: "")
    end
    assert_response :unprocessable_entity
  end

  test "le pot de miel ne crée rien" do
    assert_no_difference -> { GiftVoucher.count } do
      post public_gift_vouchers_path(@hub.slug), params: form.merge(website: "spam")
    end
  end

  test "à l'inscription, le code règle la place : paiement reçu, pas de réduction" do
    activity = Project.create!(hub: @hub, name: "Experience de mars", kind: "academy", training_type: @type,
                               registration_mode: "open", academy_status: "planned", creator: @user)
    activity.project_memberships.create!(user: @user)
    list_rec = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    cat = Recording.compose!(bucket: activity, creator: @user, parent: list_rec,
                             recordable: ParticipantCategory.new(label: "Participation", price_cents: 5_000)).recordable
    token = list_rec.recordable.ensure_registration_token!

    voucher = GiftVoucher.order!(kind: @kind, places: 1, buyer_name: "Léa Fictive", buyer_email: "lea@exemple.org",
                                 recipient_name: "Tom", recipient_email: "tom@exemple.org", delivery: "now")
    voucher.pending_payment.update!(status: "paid", paid_at: Time.current)

    get public_registration_path(token)
    assert_select "[data-testid=promo-code]"

    post public_registration_path(token), params: { participant: {
      contact_name: "Tom Fictif", email: "tom@exemple.org", phone: "0470 12 34 56", terms: "1",
      participant_category_id: cat.id, payment_type: "full", promo_code: voucher.code.downcase
    } }
    assert_redirected_to public_registration_confirmation_path(token)

    pa = list_rec.children.where(recordable_type: "Participant").order(:id).last.recordable
    assert_equal 0, pa.discount_cents
    assert_equal 5_000, pa.expected_cents
    assert_equal 5_000, pa.paid_cents
    assert_equal 0, pa.pending_cents
    assert pa.seat_taken?
    assert_equal 0, voucher.reload.remaining_places

    # Le bon est épuisé : un second usage est refusé.
    assert_no_difference -> { Participant.count } do
      post public_registration_path(token), params: { participant: {
        contact_name: "Zoé Fictive", email: "zoe@exemple.org", phone: "0470 12 34 57", terms: "1",
        participant_category_id: cat.id, payment_type: "full", promo_code: voucher.code
      } }
    end
    assert_response :unprocessable_entity
  end
end
