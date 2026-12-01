require "test_helper"

# Epic #355 (P2) — barème des cotisations : liste, ajout d'une période (montant en
# euros → cents), garde de suppression (période commencée = intouchable), isolation hub.
class AdministratioMembershipFeeRatesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "la liste rend les périodes tarifaires du hub" do
    @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2000, valid_from: Date.new(2026, 1, 1))
    get administratio_membership_fee_rates_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.membership_fee_rates.title")
    assert_select "[data-testid=rate-row]", count: @hub.membership_fee_rates.count
  end

  test "ajouter une période future convertit les euros en cents" do
    assert_difference -> { @hub.membership_fee_rates.count }, 1 do
      post administratio_membership_fee_rates_path, params: { membership_fee_rate: {
        membership_type: "effectif", amount_euros: "65,50", valid_from: "2028-01-01", valid_until: "2028-12-31"
      } }
    end
    rate = @hub.membership_fee_rates.order(:id).last
    assert_equal 6550, rate.amount_cents
  end

  test "supprimer une période future passe, une période commencée est refusée" do
    future = @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2000, valid_from: Date.current + 1.year)
    started = @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2000, valid_from: Date.current - 1.month)

    assert_difference -> { @hub.membership_fee_rates.count }, -1 do
      delete administratio_membership_fee_rate_path(future)
    end

    assert_no_difference -> { @hub.membership_fee_rates.count } do
      delete administratio_membership_fee_rate_path(started)
    end
    assert flash[:alert].present?
  end

  test "une période d'un autre hub est introuvable (404)" do
    other = hubs(:catalunya).membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2000, valid_from: Date.current + 1.year)
    delete administratio_membership_fee_rate_path(other)
    assert_response :not_found
  end
end
