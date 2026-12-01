require "test_helper"

# Academy (2026-10-07) — l'écran Réglages › Codes promo : grant-gated, hub-scopé,
# création avec prix cible, suppression refusée à un code déjà utilisé ; et la
# trace sur le bureau des inscriptions et dans le Bilan.
class AcademioPromoCodesWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @activity = Project.create!(hub: @hub, name: "Focus sur ton jardin-forêt", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
  end

  test "créer un code au prix final, activé pour une activité" do
    get academio_promo_codes_path
    assert_response :success
    assert_select "[data-testid=academio-subtab-promo_codes][aria-current=page]"
    assert_select "[data-testid=promo-activity][value='#{@activity.id}']"

    assert_difference -> { @hub.promo_codes.count }, 1 do
      post academio_promo_codes_path, params: { promo_code: {
        code: "focus790", discount_kind: "price", target_price_euros: "790", amount_off_euros: "",
        percent_off: "", activity_ids: [ "", @activity.id.to_s ], active: "1"
      } }
    end
    assert_redirected_to academio_promo_codes_path
    code = @hub.promo_codes.last
    assert_equal "FOCUS790", code.code
    assert_equal 79_000, code.amount_cents
    assert_equal [ @activity.id ], code.activity_ids

    get academio_promo_codes_path
    assert_select "[data-testid=promo-code-title]", text: "FOCUS790"
    assert_select "[data-testid=promo-code-summary]", text: /790/
  end

  test "un code d'un autre hub n'est pas joignable" do
    ailleurs = hubs(:catalunya).promo_codes.create!(code: "ELSEWHERE", discount_kind: "percent", percent_off: 10)
    get edit_academio_promo_code_path(ailleurs)
    assert_response :not_found
  end

  test "un code utilisé ne se supprime pas, et se voit sur l'inscription et au Bilan" do
    code = @hub.promo_codes.create!(code: "FOCUS790", discount_kind: "price", amount_cents: 79_000, activity_ids: [ @activity.id ])
    list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    cat = Recording.compose!(bucket: @activity, creator: @user, parent: list,
      recordable: ParticipantCategory.new(label: "Participation", price_cents: 98_000)).recordable
    contact = @hub.contacts.people.create!(first_name: "Ana", last_name: "Lopez")
    Recording.compose!(bucket: @activity, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, participant_category: cat, status: "registered",
                                  promo_code: code, discount_cents: 19_000))

    assert_no_difference -> { PromoCode.count } do
      delete academio_promo_code_path(code)
    end
    assert_redirected_to edit_academio_promo_code_path(code)

    get participant_list_path(list)
    assert_select "[data-testid=promo-badge]", text: /FOCUS790/

    get academio_finances_path
    assert_select "[data-testid=finances-discounts]", text: /190/
  end
end
