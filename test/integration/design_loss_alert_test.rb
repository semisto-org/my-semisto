require "test_helper"

# 2026-10-24 (Michael) — un projet de design EN COURS qui glisse vers une perte :
# « À surveiller » dès 80 % de l'offre en dépenses ventilées, « En perte » au-delà.
# Un badge à l'écran (Design Lab, Reporting) et un ping de Nova, une fois par seuil.
class DesignLossAlertTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    financio_grant!(@user)
    conceptio_grant!(@user)
    @chapelle = @world[:project] # offre 18 400, dépenses 1 850, en mise en œuvre
    @chapelle.project_memberships.find_or_create_by!(user: users(:one))
  end

  def depense!(cents)
    expense = @hub.expenses.create!(name: "Freelance", amount_excl_vat_cents: cents, vat_rate: "0", status: "paid",
                                    invoice_date: Date.current - 2, category: "Prestations", structure: @world[:structure])
    expense.allocations.create!(project: @chapelle, amount_cents: cents)
  end

  def pings_to(user)
    PingMessage.joins(ping_conversation: :ping_participants)
               .where(creator: User.nova, ping_participants: { user_id: user.id })
  end

  test "les seuils : rien sous 80 %, à surveiller de 80 à 100 %, en perte au-delà, rien sans offre" do
    assert_nil Financio::DesignLossAlert.level(10_000, 7_999)
    assert_equal "watch", Financio::DesignLossAlert.level(10_000, 8_000)
    assert_equal "watch", Financio::DesignLossAlert.level(10_000, 10_000)
    assert_equal "loss", Financio::DesignLossAlert.level(10_000, 10_001)
    assert_nil Financio::DesignLossAlert.level(nil, 50_000)
  end

  test "un ping par seuil franchi, aux membres du projet et à la lentille Finances, puis réarmé" do
    depense!(1_300_000) # 1 850 + 13 000 = 14 850 / 18 400 = 81 %
    assert_difference -> { pings_to(@user).count } => 1, -> { pings_to(users(:one)).count } => 1 do
      Financio::DesignLossAlert.check_hub!(@hub)
    end
    assert_equal "watch", @chapelle.reload.design_loss_alert_level
    assert_match "à surveiller", pings_to(@user).last.body
    assert_match "81 %", pings_to(@user).last.body

    assert_no_difference -> { pings_to(@user).count } do
      Financio::DesignLossAlert.check_hub!(@hub) # même seuil : silence
    end

    depense!(400_000) # 18 850 > 18 400
    assert_difference -> { pings_to(@user).count } => 1 do
      Financio::DesignLossAlert.check_hub!(@hub)
    end
    assert_equal "loss", @chapelle.reload.design_loss_alert_level
    assert_match "passe en perte", pings_to(@user).last.body

    @chapelle.update!(design_quote_cents: 5_000_000) # offre revue : l'alerte se réarme
    Financio::DesignLossAlert.check_hub!(@hub)
    assert_nil @chapelle.reload.design_loss_alert_level
  end

  test "un projet terminé ne déclenche rien" do
    @chapelle.update!(design_phase: "completed")
    depense!(3_000_000)
    assert_no_difference -> { PingMessage.count } do
      Financio::DesignLossAlert.check_hub!(@hub)
    end
  end

  test "le badge sur Design Lab et le bandeau sur le Reporting" do
    depense!(1_700_000) # 18 850 > 18 400
    sign_in_as @user
    post switch_hub_path(@hub)

    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-row] [data-testid=financio-loss-badge][data-level=loss]", text: /En perte/

    get project_reporting_path(@chapelle, ancienne: 1)
    assert_select "[data-testid=reporting-design-loss-alert][data-level=loss]", text: /dépassent l'offre/
  end

  test "sans alerte, ni badge ni bandeau" do
    sign_in_as @user
    post switch_hub_path(@hub)
    get conceptio_reporting_path
    assert_select "[data-testid=financio-loss-badge]", count: 0
    get project_reporting_path(@chapelle, ancienne: 1)
    assert_select "[data-testid=reporting-design-loss-alert]", count: 0
  end
end
