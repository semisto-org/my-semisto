require "test_helper"

# v2, la vie d'une mission des Food Forest Heroes côté membre
# (POST/DELETE /api/v1/my/missions/:id/updates, pause, renew, handover,
# assignments/:id/remove, complete, thanks). Jumeau de `MissionLifeTest` (v1) :
# - nouvelles : un Hero, le référent ou un admin ; un simple membre n'y écrit pas ;
#   la photo vient d'un envoi direct à MOI pour le hub de la mission ; on retire
#   la sienne (un admin retire toutes) ;
# - pause : trois mois au plus, puis la reprise ; « Je continue » ; le relais
#   rouvre la place et prévient le référent ;
# - un admin retire un Hero (motif privé) et déclare la mission accomplie ;
# - les mercis : un Hero actif, jamais soi-même ;
# - en prise d'identité : 403 impersonation_refused ; renouveler, relais, retrait
#   et « accomplie » sont des gestes d'écran (403 screen_only avec un jeton).
# Personnes fictives.
class ApiMyMissionLifeTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin_user = users(:one)
    @admin = @admin_user.member
    @user = users(:two)
    @hero = @user.member
    [ @hero, @admin ].each do |member|
      next if member.asbl_member?
      MemberEnrollment.create!(member: member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, duration_kind: "role", hours_envelope: 4,
                               referent: @admin, status: "filled", category: "nursery_school")
    @assignment = @mission.assignments.create!(member: @hero, assigned_by: @admin)
    @assignment.accept!
    @pair = Member.create!(name: "Camille Lambert", email: "camille.lambert@exemple.org")
    MemberEnrollment.create!(member: @pair, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    sign_in_as @user
  end

  def json = JSON.parse(response.body)
  def url(rest) = "/api/v1/my/missions/#{@mission.id}/#{rest}"

  def impersonate!
    @admin_user.update!(superadmin: true)
    sign_in_as @admin_user
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
  end

  def image_blob(user: @user, hub: @hub, type: "image/png")
    ActiveStorage::Blob.create_and_upload!(io: File.open(file_fixture("avatar.png")), filename: "avatar.png", content_type: type, identify: false,
                                           metadata: { "api_upload" => { "user_id" => user.id, "hub_id" => hub.id } })
  end

  test "un Hero donne des nouvelles, avec une photo envoyée par lui ; la mission relue les porte" do
    post url("updates"), headers: ORIGINE, as: :json, params: { body: "<p>Vingt sachets triés ce mois-ci.</p>", photo: image_blob.signed_id }
    assert_response :created
    update = @mission.updates.sole
    assert_equal [ @hero, Date.current.beginning_of_month ], [ update.author, update.month ]
    assert update.photo.attached?
    assert_equal I18n.t("missions.updates.saved"), json["notice"]
    item = json.dig("member_mission", "updates", "items").sole
    assert_equal true, item["can_delete"]
    assert_match(/Vingt sachets/, item["body_html"])
  end

  test "une nouvelle vide, une photo qui n'est pas la mienne ou pas une image : refusée au champ" do
    assert_no_difference -> { MissionUpdate.count } do
      post url("updates"), headers: ORIGINE, as: :json, params: { body: "<p></p>" }
      assert_response :unprocessable_content
      assert_equal "body", json.dig("error", "field")

      post url("updates"), headers: ORIGINE, as: :json, params: { body: "<p>Un mot</p>", photo: image_blob(user: @admin_user).signed_id }
      assert_response :unprocessable_content
      assert_equal "invalid_signed_id", json.dig("error", "code")
      assert_equal "photo", json.dig("error", "field")

      post url("updates"), headers: ORIGINE, as: :json, params: { body: "<p>Un mot</p>", photo: image_blob(type: "application/pdf").signed_id }
      assert_response :unprocessable_content
      assert_equal "photo", json.dig("error", "field")
    end
  end

  test "un simple membre n'écrit pas de nouvelle ; une mission accomplie n'en reçoit plus" do
    @assignment.end!(kind: "handover")
    post url("updates"), headers: ORIGINE, as: :json, params: { body: "<p>Encore moi</p>" }
    assert_response :not_found

    sign_in_as @admin_user
    @mission.update!(status: "completed")
    post url("updates"), headers: ORIGINE, as: :json, params: { body: "<p>Trop tard</p>" }
    assert_response :unprocessable_content
    assert_equal "mission_closed", json.dig("error", "code")
  end

  test "on retire sa nouvelle, pas celle d'un autre ; un admin retire n'importe laquelle" do
    mine = @mission.updates.create!(author: @hero, body: "<p>Ma nouvelle</p>")
    other = @mission.updates.create!(author: @admin, body: "<p>Celle du référent</p>")
    delete url("updates/#{other.id}"), headers: ORIGINE
    assert_response :not_found
    assert MissionUpdate.exists?(other.id)
    delete url("updates/#{mine.id}"), headers: ORIGINE
    assert_response :success
    assert_not MissionUpdate.exists?(mine.id)

    sign_in_as @admin_user
    delete url("updates/#{@mission.updates.create!(author: @hero, body: "<p>Autre</p>").id}"), headers: ORIGINE
    assert_response :success
  end

  test "la pause, puis la reprise ; trois mois au plus" do
    post url("pause"), headers: ORIGINE, as: :json, params: { until: (Date.current + 4.months).iso8601 }
    assert_response :unprocessable_content
    assert_equal "until", json.dig("error", "field")
    assert_nil @assignment.reload.paused_until

    post url("pause"), headers: ORIGINE, as: :json, params: { until: (Date.current + 1.month).iso8601 }
    assert_response :success
    assert @assignment.reload.paused?
    assignment = json.dig("member_mission", "assignment")
    assert_equal [ true, true ], [ assignment["paused"], assignment["paused_until"].present? ]

    delete url("pause"), headers: ORIGINE
    assert_response :success
    assert_not @assignment.reload.paused?
  end

  test "une pause sans date ou avec une date illisible : 422, rien d'écrit" do
    [ {}, { until: "bientôt" }, { until: 42 } ].each do |params|
      post url("pause"), headers: ORIGINE, as: :json, params: params
      assert_response :unprocessable_content
    end
    assert_nil @assignment.reload.paused_until
  end

  test "« Je continue » : la date de renouvellement est posée" do
    @assignment.update!(engagement_accepted_at: 7.months.ago)
    assert @assignment.reload.renewal_due?
    post url("renew"), headers: ORIGINE
    assert_response :success
    assert_not @assignment.reload.renewal_due?
    assert_equal I18n.t("missions.life.renewed"), json["notice"]
  end

  test "passer le relais rouvre la place et prévient le référent" do
    assert_enqueued_email_with MissionMailer, :handover, args: ->(args) { args.first == @assignment } do
      post url("handover"), headers: ORIGINE, as: :json, params: { handover_note: "Le carnet est sur l'étagère du haut." }
    end
    assert_response :success
    @assignment.reload
    assert_equal [ "ended", "handover", "Le carnet est sur l'étagère du haut." ], [ @assignment.status, @assignment.end_kind, @assignment.handover_note ]
    assert_equal "open", @mission.reload.status
    assert_nil json.dig("member_mission", "assignment")
  end

  test "sans être Hero de la mission, ni pause ni renouvellement ni relais : 404" do
    sign_in_as users(:one)
    %w[renew handover].each do |action|
      post url(action), headers: ORIGINE
      assert_response :not_found
    end
    post url("pause"), headers: ORIGINE, as: :json, params: { until: (Date.current + 1.week).iso8601 }
    assert_response :not_found
  end

  test "un admin retire un Hero : motif privé, jamais lu par un autre membre" do
    sign_in_as @admin_user
    post url("assignments/#{@assignment.id}/remove"), headers: ORIGINE, as: :json, params: { reason: "Plus disponible" }
    assert_response :success
    assert_equal [ "removed", "Plus disponible" ], [ @assignment.reload.end_kind, @assignment.end_reason ]
    assert_equal "open", @mission.reload.status
    assert_match(/Plus disponible/, json.dig("member_mission", "team", "past").sole["removal_reason"])

    sign_in_as @user
    get "/api/v1/my/missions/#{@mission.id}"
    assert_nil json.dig("member_mission", "team", "past")&.first&.fetch("removal_reason")
  end

  test "retirer ou déclarer accomplie : 404 pour un membre qui n'est pas admin du hub" do
    post url("assignments/#{@assignment.id}/remove"), headers: ORIGINE, as: :json, params: { reason: "x" }
    assert_response :not_found
    post url("complete"), headers: ORIGINE
    assert_response :not_found
    assert_equal "active", @assignment.reload.status
    assert_equal "filled", @mission.reload.status
  end

  test "un admin déclare la mission accomplie : chaque Hero reçoit un merci" do
    sign_in_as @admin_user
    assert_enqueued_emails 1 do
      post url("complete"), headers: ORIGINE
    end
    assert_response :success
    assert_equal "completed", @mission.reload.status
    assert_equal "completed", @assignment.reload.end_kind
    assert_equal "completed", json.dig("member_mission", "status", "key")

    post url("complete"), headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "already_completed", json.dig("error", "code")
  end

  test "l'écusson : l'admin voit l'état et lance la génération ; sans clé rien ne part ; un membre n'y touche pas" do
    key_before = ENV["MAGNIFIC_API_KEY"]
    get "/api/v1/my/missions/#{@mission.id}"
    assert_nil json.dig("member_mission", "crest"), "un simple membre ne voit pas le geste"
    post url("crest"), headers: ORIGINE
    assert_response :not_found

    sign_in_as @admin_user
    ENV.delete("MAGNIFIC_API_KEY")
    get "/api/v1/my/missions/#{@mission.id}"
    assert_equal({ "status" => nil, "error" => nil, "configured" => false, "attached" => false }, json.dig("member_mission", "crest"))
    post url("crest"), headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "crest_no_key", json.dig("error", "code")
    assert_match "MAGNIFIC_API_KEY", json.dig("error", "message")
    assert_nil @mission.reload.crest_status

    ENV["MAGNIFIC_API_KEY"] = "test"
    fake = Object.new
    def fake.start(_prompt) = "task-7"
    stub_singleton(Magnific::Client, :new, ->(**) { fake }) do
      post url("crest"), headers: ORIGINE
    end
    assert_response :success
    assert_equal I18n.t("missions.crest.started"), json["notice"]
    assert_equal [ "pending", "task-7" ], [ @mission.reload.crest_status, @mission.crest_task_id ]
    assert_equal "pending", json.dig("member_mission", "crest", "status")

    assert_no_enqueued_jobs only: MissionCrestJob do
      post url("crest"), headers: ORIGINE
    end
    assert_response :success
    assert_equal I18n.t("missions.crest.pending"), json["notice"], "déjà en cours : rien ne repart"
  ensure
    key_before.nil? ? ENV.delete("MAGNIFIC_API_KEY") : ENV["MAGNIFIC_API_KEY"] = key_before
  end

  test "l'écusson : un échec se dit, et une idée proposée n'a pas le geste" do
    key_before = ENV["MAGNIFIC_API_KEY"]
    ENV["MAGNIFIC_API_KEY"] = "test"
    sign_in_as @admin_user
    refusal = Object.new
    def refusal.start(_prompt) = raise(Magnific::Error, "quota atteint")
    stub_singleton(Magnific::Client, :new, ->(**) { refusal }) do
      post url("crest"), headers: ORIGINE
    end
    assert_response :unprocessable_content
    assert_equal "crest_failed", json.dig("error", "code")
    assert_match "quota atteint", json.dig("error", "message")
    get "/api/v1/my/missions/#{@mission.id}"
    assert_equal "failed", json.dig("member_mission", "crest", "status")
    assert_match "quota atteint", json.dig("member_mission", "crest", "error")

    idea = Mission.create!(hub: @hub, title: "Une idée", places: 1, status: "proposed", created_by: @hero)
    get "/api/v1/my/missions/#{idea.id}"
    assert_nil json.dig("member_mission", "crest")
    post "/api/v1/my/missions/#{idea.id}/crest", headers: ORIGINE
    assert_response :not_found
  ensure
    key_before.nil? ? ENV.delete("MAGNIFIC_API_KEY") : ENV["MAGNIFIC_API_KEY"] = key_before
  end

  test "la liste dit qui peut accomplir, remercier et retirer" do
    get "/api/v1/my/missions/#{@mission.id}"
    mission = json["member_mission"]
    assert_equal [ false, @mission.hub_id ], [ mission["can_complete"], mission["hub_id"] ]
    assert_equal false, mission.dig("team", "heroes").sole["can_thank"], "on ne se remercie pas soi-même"

    sign_in_as @admin_user
    get "/api/v1/my/missions/#{@mission.id}"
    mission = json["member_mission"]
    assert_equal true, mission["can_complete"]
    hero = mission.dig("team", "heroes").sole
    assert_equal [ true, true, @assignment.id ], [ hero["can_thank"], hero["can_remove"], hero["assignment_id"] ]
  end

  test "remercier un Hero actif, avec un mot ; jamais soi-même, jamais un inconnu" do
    sign_in_as @admin_user
    post url("thanks"), headers: ORIGINE, as: :json, params: { to_member_id: @hero.id, note: "  Merci pour samedi  " }
    assert_response :created
    thanks = @mission.thanks.sole
    assert_equal [ @admin, @hero, "Merci pour samedi" ], [ thanks.from_member, thanks.to_member, thanks.note ]
    assert_equal 1, json.dig("member_mission", "team", "thanks_count")

    sign_in_as @user
    post url("thanks"), headers: ORIGINE, as: :json, params: { to_member_id: @hero.id }
    assert_response :unprocessable_content
    assert_equal "invalid", json.dig("error", "code")
    post url("thanks"), headers: ORIGINE, as: :json, params: { to_member_id: @pair.id }
    assert_response :not_found
    assert_equal 1, @mission.thanks.count
  end

  test "la mission d'un autre hub n'existe pas pour ces gestes" do
    other = Hub.create!(name: "Hub d'ailleurs", slug: "ailleurs-#{SecureRandom.hex(3)}")
    elsewhere = Mission.create!(hub: other, title: "Ailleurs", places: 1, duration_kind: "role", status: "filled")
    post "/api/v1/my/missions/#{elsewhere.id}/thanks", headers: ORIGINE, as: :json, params: { to_member_id: @hero.id }
    assert_response :not_found
    post "/api/v1/my/missions/#{elsewhere.id}/updates", headers: ORIGINE, as: :json, params: { body: "<p>Non</p>" }
    assert_response :not_found
  end

  test "même origine exigée pour écrire avec la session" do
    post url("renew")
    assert_response :forbidden
    assert_equal "cross_origin", json.dig("error", "code")
    assert_equal "active", @assignment.reload.status
  end

  test "en prise d'identité, tous ces gestes sont refusés" do
    impersonate!
    [ [ :post, "updates", { body: "<p>Au nom du membre</p>" } ], [ :post, "pause", { until: (Date.current + 1.week).iso8601 } ],
      [ :delete, "pause", {} ], [ :post, "renew", {} ], [ :post, "handover", {} ], [ :post, "complete", {} ], [ :post, "crest", {} ],
      [ :post, "assignments/#{@assignment.id}/remove", {} ], [ :post, "thanks", { to_member_id: @hero.id } ] ].each do |verb, path, params|
      send(verb, url(path), headers: ORIGINE, as: :json, params: params)
      assert_response :forbidden, "#{verb} #{path}"
      assert_equal "impersonation_refused", json.dig("error", "code")
    end
    assert_equal 0, @mission.updates.count
    assert_equal "active", @assignment.reload.status
    assert_nil @assignment.paused_until
    assert_empty @mission.thanks
  end

  test "un jeton : les gestes qui engagent sont ceux de l'écran seul ; sans projecto, rien" do
    token = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    %w[renew handover].each do |action|
      post url(action), headers: auth
      assert_response :forbidden
      assert_equal "screen_only", json.dig("error", "code")
    end
    assert_equal "active", @assignment.reload.status

    without = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    post url("thanks"), headers: { "Authorization" => "Bearer #{without.raw_token}", "X-Hub-Id" => @hub.id.to_s }, as: :json, params: { to_member_id: @hero.id }
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end
end
