require "test_helper"

# La relecture de ce que le contrôle nocturne des Semos a retenu (ISC-1610),
# dans Finances › Semos et par l'API : valider crédite la nuit suivante, écarter
# demande un mot que la personne reçoit. Le droit Finances du hub, seulement.
class FinancioSemosFlagsTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 10, 16, 9, 0)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @wallet = Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
    project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @sheet = Current.set(user: nil, session: nil) do
      Recording.compose!(bucket: project, creator: users(:one), parent: nil, title: "temps",
                         recordable: Timesheet.new(user: users(:one), hours: 14, billable: false, worked_on: Date.new(2026, 10, 14))).recordable
    end
    @reviewer = users(:two)
    financio_grant!(@reviewer)
    Semos::Control.run!(on: Date.current)
    @flag = SemosFlag.sole
  end

  teardown { travel_back }

  def sign_in_reviewer
    sign_in_as @reviewer
    post switch_hub_path(@hub)
  end

  test "les emails du contrôle : la personne sait ce qui attend, le pilotage ce qu'il a à relire" do
    member_mail = MySemistoMailer.semos_flagged(member: members(:one_member), flag_ids: [ @flag.id ])
    assert_equal I18n.t("my_semisto.mailer.semos_flagged.subject", count: 1), member_mail.subject
    assert_match "Jardin de l'école · 14 octobre 2026 · 14 h", member_mail.text_part.body.to_s
    assert_match "au-delà de 12 h dans une journée", member_mail.html_part.body.to_s

    review_mail = SemosMailer.flags_to_review(user: @reviewer, hub: @hub, flag_ids: [ @flag.id ])
    assert_equal [ @reviewer.email_address ], review_mail.to
    assert_match "#semos-flags", review_mail.html_part.body.to_s
    assert_match users(:one).full_name, review_mail.text_part.body.to_s
  end

  # F8 : l'écran est en v2 (son API dit la ligne retenue) ; le geste v1 reste
  # et ramène à l'écran, que son adresse v1 ouvre en v2.
  test "Finances › Semos montre la ligne retenue ; valider la libère et prévient la personne" do
    sign_in_reviewer
    get "/api/v1/my/finances/semos", as: :json
    a_relire = JSON.parse(response.body).dig("finances_semos", "flags", "to_review")
    assert_equal [ @flag.id ], a_relire.map { _1["id"] }
    assert_match(/14 h pointées le 14 octobre 2026/, a_relire.sole["reason"])

    assert_enqueued_email_with MySemistoMailer, :semos_flag_reviewed, params: nil, args: [ { flag_id: @flag.id, member: members(:one_member) } ] do
      patch financio_clear_semos_flag_path(@flag)
    end
    assert_redirected_to financio_semos_path(anchor: "semos-flags")
    assert_equal [ "cleared", @reviewer ], [ @flag.reload.status, @flag.reviewed_by ]

    follow_redirect!
    assert_redirected_to "/app/finances/semos"
    get "/api/v1/my/finances/semos", as: :json
    flags = JSON.parse(response.body).dig("finances_semos", "flags")
    assert_empty flags["to_review"]
    assert_match(/validée par/, flags["reviewed"].sole["decision"])

    assert_equal 1, Semos::Emission.run!(on: Date.current).granted
    assert_equal 500 + 1400, @wallet.balance_cents
  end

  test "écarter demande un mot ; la personne le reçoit, la ligne n'est pas créditée" do
    sign_in_reviewer
    patch financio_reject_semos_flag_path(@flag), params: { note: "  " }
    assert_equal "pending", @flag.reload.status
    assert_equal I18n.t("semos.flags.errors.note_required").upcase_first, flash[:alert]

    patch financio_reject_semos_flag_path(@flag), params: { note: "Deux journées en une ? On s'appelle." }
    assert_equal [ "rejected", "Deux journées en une ? On s'appelle." ], [ @flag.reload.status, @flag.review_note ]
    mail = MySemistoMailer.semos_flag_reviewed(flag_id: @flag.id, member: members(:one_member))
    assert_equal I18n.t("my_semisto.mailer.semos_flag_reviewed.rejected.subject"), mail.subject
    assert_match "Deux journées en une ? On s&#39;appelle.", mail.html_part.body.to_s

    assert_equal 0, Semos::Emission.run!(on: Date.current).granted

    # on a parlé avec la personne, elle avait raison : une ligne écartée se valide encore
    patch financio_clear_semos_flag_path(@flag)
    assert_equal "cleared", @flag.reload.status
  end

  test "sans le droit Finances, ni l'écran ni les gestes ; un signalement d'un autre hub est introuvable" do
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    patch financio_clear_semos_flag_path(@flag)
    assert_equal "pending", @flag.reload.status

    other = Hub.create!(name: "Les 4 Sources", slug: "quatre-sources")
    foreign = SemosFlag.create!(hub: other, kind: "day_total", user: users(:one), hours: 13, worked_on: Date.current, data: {})
    sign_in_reviewer
    patch financio_clear_semos_flag_path(foreign)
    assert_response :not_found
    assert_equal "pending", foreign.reload.status
  end

  test "Mes Semos dit ce qui attend une relecture" do
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(members(:one_member)) }
    get "/my/semos"
    assert_select "[data-testid=semos-held]", text: /14 Semos attendent une relecture/
  end

  test "l'API : lire ce qui est retenu, valider, écarter avec un mot ; scope financio" do
    token = ApiToken.create!(user: @reviewer, hub: @hub, name: "test", scopes: %w[projecto financio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/financio/semos/flags", params: { status: "pending" }, headers: auth
    assert_response :success
    row = JSON.parse(response.body)["semos_flags"].sole
    assert_equal [ @flag.id, "day_total", "pending", "Jardin de l'école · 14 octobre 2026 · 14 h" ], row.values_at("id", "kind", "status", "line")

    patch "/api/v1/financio/semos/flags/#{@flag.id}/reject", headers: auth
    assert_response :unprocessable_entity
    assert_equal "note_required", JSON.parse(response.body).dig("error", "code")
    assert_equal I18n.t("semos.flags.errors.note_required").upcase_first, JSON.parse(response.body).dig("error", "message")

    patch "/api/v1/financio/semos/flags/#{@flag.id}/reject", params: { note: "On en parle" }, headers: auth
    assert_response :success
    assert_equal "rejected", @flag.reload.status
    patch "/api/v1/financio/semos/flags/#{@flag.id}/reject", params: { note: "Encore" }, headers: auth
    assert_response :conflict
    assert_equal "already_reviewed", JSON.parse(response.body).dig("error", "code")

    patch "/api/v1/financio/semos/flags/#{@flag.id}/clear", headers: auth
    assert_response :success
    assert_equal "cleared", JSON.parse(response.body).dig("semos_flag", "status")

    plain = ApiToken.create!(user: @reviewer, hub: @hub, name: "sans", scopes: %w[projecto])
    get "/api/v1/financio/semos/flags", headers: { "Authorization" => "Bearer #{plain.raw_token}" }
    assert_response :forbidden
  end

  test "un mot qui n'est pas une chaîne est refusé, à l'écran comme par l'API, et rien ne part" do
    sign_in_reviewer
    assert_no_enqueued_emails do
      patch financio_reject_semos_flag_path(@flag), params: { note: { a: "1" } }
    end
    assert_equal [ "pending", nil ], [ @flag.reload.status, @flag.review_note ]
    assert_equal I18n.t("semos.flags.errors.note_required").upcase_first, flash[:alert]

    token = ApiToken.create!(user: @reviewer, hub: @hub, name: "test", scopes: %w[projecto financio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    assert_no_enqueued_emails do
      patch "/api/v1/financio/semos/flags/#{@flag.id}/reject", params: { note: { a: "1" } }, headers: auth
    end
    assert_response :unprocessable_entity
    assert_equal "note_required", JSON.parse(response.body).dig("error", "code")
    patch "/api/v1/financio/semos/flags/#{@flag.id}/reject", params: { note: [ "On en parle" ] }, headers: auth
    assert_response :unprocessable_entity
    assert_equal [ "pending", nil ], [ @flag.reload.status, @flag.review_note ]
  end

  test "l'API : un statut qui n'est pas une chaîne ne filtre rien et ne lève pas" do
    token = ApiToken.create!(user: @reviewer, hub: @hub, name: "test", scopes: %w[projecto financio])
    get "/api/v1/financio/semos/flags?status[a]=1", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal [ @flag.id ], JSON.parse(response.body)["semos_flags"].map { _1["id"] }
  end
end
