require "test_helper"

# Étape 7 de la refonte (2026-10-17) — LE PONT AVEC LE DESIGNER. L'offre se
# prépare et s'accepte dans le Semisto Designer ; la carte du projet (outil
# « Semisto Designer ») en rapporte le budget à sa lecture, et le Reporting du
# projet le met face aux heures prestées, comme un devis de Terranova.
class ReportingOffreDesignerTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @project = Project.create!(hub: @hub, name: "Flaya", kind: "design", creator: @user, access: "all_access", design_phase: "implementation")
    @outil = @project.install_tool!(kind: "designer_map", creator: @user, url: "https://terranova.semisto.org/maps/14")
  end

  def carte_avec_offre!(total_htva: 8_264.46, accepted_at: Time.current.iso8601, hours_min: 40, hours_max: 52)
    @outil.store_designer_card!(
      "id" => 14, "name" => "Flaya", "palette" => {}, "plants" => [], "water" => [], "boundary" => [],
      "offer" => { "url" => "https://terranova.semisto.org/maps/14/offer", "versions" => 2,
                   "accepted" => { "number" => 2, "label" => "V2", "accepted_at" => accepted_at, "total_tvac" => 10_000.0,
                                   "total_htva" => total_htva, "hours_min" => hours_min, "hours_max" => hours_max } }
    )
  end

  test "une carte de terranova.semisto.org est reconnue, comme celles de designer.semisto.org" do
    assert_equal 14, @outil.designer_map_id
    assert_equal 14, SemistoDesigner.map_id_from("https://designer.semisto.org/maps/14")
  end

  test "l'offre acceptée du Designer devient le budget du projet, en HT" do
    carte_avec_offre!
    report = Financio::ProjectReport.new(@project)
    assert report.budget.designer?
    assert_equal 826_446, report.quote_cents
    assert_equal "V2", report.budget.version
    assert_equal "https://terranova.semisto.org/maps/14/offer", report.budget.url

    row = Financio::DesignPortfolio.new(Financio::Scope.new(hub: @hub)).rows.find { _1.project == @project }
    assert_equal 826_446, row.quote_cents
  end

  test "sans offre acceptée, rien ne remonte ; un outil désactivé ne compte pas" do
    @outil.store_designer_card!("id" => 14, "name" => "Flaya", "offer" => { "url" => "x", "versions" => 1, "accepted" => nil })
    assert_nil Financio::ProjectReport.new(@project).budget

    carte_avec_offre!
    @outil.update!(enabled: false)
    assert_nil Financio::ProjectReport.new(@project).budget
  end

  test "le plus récemment accepté fait foi, devis Terranova ou offre du Designer" do
    carte_avec_offre!(accepted_at: 10.days.ago.iso8601)
    financio_quote!(@project, creator: @user, subtotal_cents: 500_000, on: Date.current)
    report = Financio::ProjectReport.new(@project)
    assert_not report.budget.designer?
    assert_equal 500_000, report.quote_cents

    carte_avec_offre!(accepted_at: 1.day.from_now.iso8601)
    assert Financio::ProjectReport.new(@project).budget.designer?
  end

  test "le Reporting montre l'offre, son lien, et les heures prévues face aux heures passées" do
    carte_avec_offre!
    financio_timesheet!(@project, user: @user, hours: 39, on: Date.current)
    sign_in_as @user
    post switch_hub_path(@hub)

    get project_reporting_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=reporting-design-quote]", text: /8[[:space:]]264[[:space:]]€/
    assert_select "[data-testid=reporting-design-quote]", text: /Offre V2 du Designer, acceptée le/
    assert_select "a[data-testid=reporting-design-offer-link][href='https://terranova.semisto.org/maps/14/offer']"
    assert_select "[data-testid=reporting-design-planned]", text: /Prévu à l'offre V2/ do
      assert_select "*", text: /40[[:space:]]h à 52[[:space:]]h/
      assert_select "p", text: /39[[:space:]]h passées, Semos compris : 75 % du maximum prévu/
    end
  end

  test "sans offre ni devis, le Reporting le dit, sans bloc d'heures prévues" do
    sign_in_as @user
    post switch_hub_path(@hub)
    get project_reporting_path(@project, ancienne: 1)
    assert_select "[data-testid=reporting-design-quote]", text: /Aucune offre acceptée, ni dans le Designer ni dans My Semisto/
    assert_select "[data-testid=reporting-design-planned]", 0
  end

  test "une lecture périmée de la carte en redemande une à l'ouverture du Reporting" do
    ENV["SEMISTO_DESIGNER_TOKEN"] = "sdp_faux"
    sign_in_as @user
    post switch_hub_path(@hub)
    clear_enqueued_jobs
    assert_enqueued_with(job: DesignerMapRefreshJob) { get project_reporting_path(@project, ancienne: 1) }
  ensure
    ENV.delete("SEMISTO_DESIGNER_TOKEN")
  end
end
