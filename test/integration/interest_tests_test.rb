require "test_helper"

# Academy › Idées (Michael, 2027-01-02): « Ça te tenterait ? », the public question about
# an idea, what the team reads of it, and the one e-mail sent when the activity happens.
class InterestTestsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    @headers = { "Authorization" => "Bearer #{ApiToken.create!(user: @me, hub: @hub, name: "t", scopes: %w[academio]).raw_token}" }
    @type = @hub.training_types.create!(name: "Mise en pratique", color: "#22C55E")
    @idea = @hub.idea_notes.create!(title: "Atelier nichoirs", training_type: @type, audience: "<p>Une journée pour fabriquer un nichoir.</p>")
    @test = @idea.create_interest_test!(question: "Un atelier nichoirs, ça te tenterait ?", periods: %w[Novembre Janvier Février], price_cents: 7500)
  end

  def answer(email, **fields)
    post public_interest_path(@test.token), params: { email: email, periods: %w[Février], price_answer: "yes" }.merge(fields)
  end

  def interest = JSON.parse(response.body).then { |b| b["academy_idea_interest"] || b["interest_test"] }

  # ── The public page ────────────────────────────────────────────────────────
  test "the page shows the question, never an answer, and 404s on an unknown token" do
    @test.answers.create!(email: "aline@exemple.org", first_name: "Aline", comment: "Avec mes enfants", periods: %w[Février])
    get public_interest_path(@test.token)
    assert_response :success
    assert_select "h1", "Un atelier nichoirs, ça te tenterait ?"
    assert_select "input[name='periods[]']", 3
    assert_select "legend", "À 75 €, tu viens ?"
    assert_no_match(/Aline|aline@|enfants/, response.body)
    get public_interest_path("inconnu")
    assert_response :not_found
  end

  test "an answer is kept once per e-mail, the last one wins, with the same thanks" do
    answer "Aline@Exemple.org ", first_name: " Aline ", comment: "Avec mes enfants", periods: %w[Février Juillet]
    assert_redirected_to public_interest_thanks_path(@test.token)
    follow_redirect!
    assert_select "h1", "Merci, c'est noté !"
    kept = @test.answers.sole
    assert_equal [ "aline@exemple.org", "Aline", %w[Février], "yes" ], [ kept.email, kept.first_name, kept.periods, kept.price_answer ]

    answer "aline@exemple.org", periods: %w[Novembre], price_answer: "too_expensive"
    assert_redirected_to public_interest_thanks_path(@test.token)
    assert_equal [ %w[Novembre], "too_expensive" ], @test.answers.sole.then { |a| [ a.periods, a.price_answer ] }
  end

  test "a missing answer is said beside its question, and what was typed stays" do
    answer "pas-une-adresse", periods: [], price_answer: "gratuit", comment: "Un prix famille ?"
    assert_response :unprocessable_entity
    assert_select "#error-periods", "Choisis au moins une période."
    assert_select "#error-price", "Choisis une réponse."
    assert_select "#error-email"
    assert_select "textarea", "Un prix famille ?"
    assert_empty @test.answers
  end

  test "without a price, the question is not asked; a robot and a closed test write nothing" do
    answer "robot@exemple.org", website: "https://exemple.org"
    assert_redirected_to public_interest_thanks_path(@test.token)
    assert_empty @test.answers
    @test.update!(price_cents: nil)
    get public_interest_path(@test.token)
    assert_select "input[name=price_answer]", 0
    answer "bruno@exemple.org", price_answer: nil
    assert_equal 1, @test.answers.count
    @test.close!
    answer "chloe@exemple.org"
    assert_select "[data-testid=interest-closed]"
    assert_equal 1, @test.answers.count
  end

  # ── The team ───────────────────────────────────────────────────────────────
  test "the team opens a test from what the idea says, then corrects and closes it" do
    idea = @hub.idea_notes.create!(title: "Balade aux orties", period: "En mai", audience: "<p>Les familles</p>")
    get "/api/v1/my/academy/ideas/#{idea.id}/interest", headers: @headers
    assert_nil interest["test"]
    assert_equal({ "question" => "Balade aux orties, ça te tenterait ?", "intro" => "Les familles", "periods" => [ "En mai" ], "price_cents" => nil }, interest["suggestion"])

    put "/api/v1/academio/ideas/#{idea.id}/interest_test", params: { periods: [ "Mai", " mai", "Juin" ], price_cents: 2500 }, headers: @headers, as: :json
    assert_response :created
    assert_equal [ %w[Mai Juin], 2500, true ], interest.values_at("periods", "price_cents", "open")
    assert_match %r{/interest/#{idea.reload.interest_test.token}\z}, interest["url"]

    put "/api/v1/academio/ideas/#{idea.id}/interest_test", params: { open: false }, headers: @headers, as: :json
    assert_response :ok
    assert_equal [ false, %w[Mai Juin] ], interest.values_at("open", "periods")
    put "/api/v1/academio/ideas/#{idea.id}/interest_test", params: { periods: [] }, headers: @headers, as: :json
    assert_response :unprocessable_content
  end

  test "the results count who can come and says yes, and never give an e-mail" do
    @test.answers.create!(email: "a@exemple.org", first_name: "Aline", comment: "Avec mes enfants", periods: %w[Février Novembre], price_answer: "yes")
    @test.answers.create!(email: "b@exemple.org", periods: %w[Février], price_answer: "too_expensive")
    @test.answers.create!(email: "c@exemple.org", periods: %w[Novembre Février], price_answer: "yes")
    get "/api/v1/my/academy/ideas/#{@idea.id}/interest", headers: @headers
    t = interest["test"]
    assert_equal({ "label" => "Février", "count" => 3, "yes" => 2 }, t["period_counts"].first)
    assert_equal({ "yes" => 2, "too_expensive" => 1, "unsure" => 0 }, t["price_counts"])
    assert_equal [ [ "Avec mes enfants", "Aline" ] ], t["comments"].map { |c| c.values_at("text", "first_name") }
    assert_no_match(/@exemple/, response.body)

    get "/api/v1/my/academy/ideas/#{@idea.id}", headers: @headers
    assert_equal({ "total" => 3, "open" => true, "to_notify" => 3, "preferred_period" => "Février" }, JSON.parse(response.body).dig("academy_idea", "interest"))

    put "/api/v1/academio/ideas/#{@idea.id}/interest_test", params: { price_cents: 9000 }, headers: @headers, as: :json
    assert_response :unprocessable_content
    assert_equal 7500, @test.reload.price_cents
  end

  test "another hub's idea does not exist, and the scope is required" do
    other = Hub.create!(name: "Ailleurs", slug: "ailleurs").idea_notes.create!(title: "Ailleurs")
    get "/api/v1/my/academy/ideas/#{other.id}/interest", headers: @headers
    assert_response :not_found
    put "/api/v1/academio/ideas/#{other.id}/interest_test", params: { periods: %w[Mai] }, headers: @headers, as: :json
    assert_response :not_found
    bare = { "Authorization" => "Bearer #{ApiToken.create!(user: @me, hub: @hub, name: "n", scopes: %w[projecto]).raw_token}" }
    get "/api/v1/my/academy/ideas/#{@idea.id}/interest", headers: bare
    assert_response :forbidden
  end

  # ── Duplicates gathered ────────────────────────────────────────────────────
  test "gathering duplicates keeps the public link, or the answers when both have a test" do
    kept = @hub.idea_notes.create!(title: "Nichoirs")
    kept.absorb!([ @idea ])
    assert_equal @test, kept.reload.interest_test

    @test.answers.create!(email: "a@exemple.org", periods: %w[Février], price_answer: "yes")
    twin = @hub.idea_notes.create!(title: "Nichoirs")
    other = twin.create_interest_test!(question: "Nichoirs ?", periods: %w[Mars], price_cents: 5000)
    other.answers.create!(email: "a@exemple.org", periods: %w[Mars], price_answer: "yes")
    other.answers.create!(email: "b@exemple.org", periods: %w[Mars], price_answer: "yes")
    kept.absorb!([ twin ])
    assert_equal({ "a@exemple.org" => "yes", "b@exemple.org" => nil }, @test.reload.answers.to_h { |a| [ a.email, a.price_answer ] })
    assert_includes @test.periods, "Mars"
    assert_not InterestTest.exists?(other.id)
  end

  # ── The one e-mail ─────────────────────────────────────────────────────────
  def plan_activity(**params)
    post "/api/v1/academio/ideas/#{@idea.id}/sessions", params: { days: [ { date: 2.months.from_now.to_date.iso8601, starts: "10:00", ends: "16:00" } ], start_workflow: false }.merge(params),
                                                        headers: @headers, as: :json
    assert_response :created
    Project.find(JSON.parse(response.body).dig("session", "id"))
  end

  test "people are warned once, when the activity is announced and not before" do
    @test.answers.create!(email: "aline@exemple.org", first_name: "Aline", periods: %w[Février])
    project = nil
    assert_no_emails { perform_enqueued_jobs { project = plan_activity(announce: true) } }
    assert project.announce_to_interested?

    perform_enqueued_jobs { project.update!(academy_status: "published") }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ [ "aline@exemple.org" ], "Atelier nichoirs : les inscriptions sont ouvertes" ], [ mail.to, mail.subject ]
    assert_includes mail.text_part.body.decoded, public_registration_path(project.training_root.recordable.registration_token)
    # Someone outside Semisto: the footer says why they receive it, not that they have an account.
    [ mail.text_part, mail.html_part ].each { |part| assert_includes CGI.unescapeHTML(part.body.decoded), I18n.t("interest_test.mailer.once") }
    assert_no_match(/fais partie d'un hub/, CGI.unescapeHTML(mail.html_part.body.decoded))
    assert_not @test.reload.open?
    assert_equal 0, @test.to_notify

    assert_no_emails { perform_enqueued_jobs { project.update!(academy_status: "confirmed") } }
    get public_interest_path(@test.token)
    assert_select "a.interest-button[href=?]", public_registration_path(project.training_root.recordable.registration_token)
  end

  test "nobody is warned unless asked, nor while registrations are by invitation" do
    @test.answers.create!(email: "aline@exemple.org", periods: %w[Février])
    assert_no_emails { perform_enqueued_jobs { plan_activity.update!(academy_status: "published") } }
    invited = plan_activity(announce: true)
    assert_no_emails { perform_enqueued_jobs { invited.update!(registration_mode: (Project::REGISTRATION_MODES - [ "open" ]).first, academy_status: "published") } }
    assert_emails(1) { perform_enqueued_jobs { invited.update!(registration_mode: "open") } }
  end
end
