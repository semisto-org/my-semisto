require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 9 : « Mon positionnement », « Pour
# toi », les alertes des nouvelles missions et la reprise du formulaire Tally.
class HeroProfileTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = members(:one_member)
    @member = members(:two_member)
    @member.update!(name: "Mohammad Ali")
    @kids = Mission.create!(hub: @hub, title: "Animer les mercredis", places: 2, category: "kids", status: "open", first_step: true)
    @nursery = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 1, category: "nursery_school", status: "open")
    @comms = Mission.create!(hub: @hub, title: "Écrire la newsletter", places: 1, category: "communication", status: "open")
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  test "sans positionnement, une invitation ; après, « Pour toi » montre ses chantiers" do
    sign_in_portal(@member)
    get "/my/missions"
    assert_select "[data-testid=positioning-invite]"
    assert_select "[data-testid=missions-for-you]", count: 0

    get "/my/missions/positioning"
    assert_select "[data-testid=positioning-form]"
    patch "/my/missions/positioning", params: { path: "discovering", chantiers: %w[kids nursery_school], time: "few_hours_month",
                                                duration: "one_off", contributions: "Je sais raconter des histoires", hero_alerts: "1" }
    assert_redirected_to "/my/missions"
    profile = HeroProfile.new(@member.reload)
    assert_equal [ "discovering", %w[kids nursery_school] ], [ profile.path, profile.chantiers ]
    assert @member.hero_alerts?

    follow_redirect!
    assert_select "[data-testid=missions-for-you] [data-testid]", minimum: 1
    for_you = css_select("[data-testid=missions-for-you]").text
    assert_match "Animer les mercredis", for_you
    assert_match "Tenir la grainothèque", for_you
    assert_no_match "newsletter", for_you
    assert_operator for_you.index("Animer les mercredis"), :<, for_you.index("Tenir la grainothèque"), "un premier pas d'abord pour qui découvre"
  end

  test "quatre chantiers, c'est un de trop" do
    sign_in_portal(@member)
    patch "/my/missions/positioning", params: { path: "practicing", chantiers: %w[kids nursery_school communication conferences] }
    assert_response :unprocessable_entity
    assert_empty HeroProfile.new(@member.reload).chantiers
  end

  test "une mission qui s'ouvre prévient ceux qui suivent son chantier, une seule fois" do
    @member.update!(hero_alerts: true, hero_profile: { "path" => "practicing", "chantiers" => [ "conferences" ] })
    stub_singleton(Mission, :hub_ids_for, ->(*) { [ @hub.id ] }) do
      mission = Mission.create!(hub: @hub, title: "Organiser la conférence de mars", places: 1, category: "conferences", status: "proposed")
      assert_no_enqueued_emails { perform_enqueued_jobs(only: MissionAlertJob) }
      mission.update!(status: "open")
      assert_enqueued_email_with MissionMailer, :new_mission, args: [ mission, @member ] do
        perform_enqueued_jobs(only: MissionAlertJob)
      end
      assert mission.reload.alerted_at
      mission.update!(status: "filled")
      mission.update!(status: "open")
      assert_no_enqueued_emails { perform_enqueued_jobs(only: MissionAlertJob) }
    end
  end

  test "la reprise Tally remplit les positionnements vides, jamais les autres" do
    @admin.update!(hero_profile: { "path" => "professional", "chantiers" => [ "transversal" ] })
    answer = ->(email, path) {
      { "responses" => [
        { "questionId" => "MOqXMM", "answer" => email },
        { "questionId" => "XGkLzg", "answer" => [ path ] },
        { "questionId" => "8kyqM5", "answer" => [ "Semisto Kids (activités avec des enfants et/ou jeunes)", "Mise en œuvre (chantiers d'implémentation)" ] },
        { "questionId" => "zzojLR", "answer" => [ "2-4h par semaine" ] },
        { "questionId" => "5kDbMo", "answer" => [ "6 mois — 1 an" ] },
        { "questionId" => "0Myday", "answer" => "De l'énergie" }
      ] }
    }
    result = HeroProfileImport.new([
      answer.(@member.email.upcase, "Je m'initie (jardin perso, lectures, MOOC)"),
      answer.(@admin.email, "Je découvre"),
      answer.("personne@example.invalid", "Je découvre")
    ]).run!
    assert_equal [ 1, 1, 1 ], [ result.imported, result.skipped_filled, result.unknown_email ]
    profile = HeroProfile.new(@member.reload)
    assert_equal [ "initiating", %w[kids implementation], "two_four_week", "six_twelve_months", "De l'énergie" ],
                 [ profile.path, profile.chantiers, profile.time, profile.duration, profile.text(:contributions) ]
    assert_equal "professional", HeroProfile.new(@admin.reload).path
  end
end
