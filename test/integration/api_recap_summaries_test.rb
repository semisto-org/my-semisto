require "test_helper"

# Le RÉSUMÉ du compte rendu (Michael, 2026-12-16) : la routine quotidienne (hors
# de l'app) lit les comptes rendus qui attendent le leur et l'écrit ; une
# personne peut le corriger, et la routine ne l'écrase plus ensuite.
class ApiRecapSummariesTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11)),
      title: "OA Semisto")
    @entry = @recording.recordable
    @auth = request_headers(@organizer)
  end

  def request_headers(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}"
  def body = JSON.parse(response.body)
  def code = body.dig("error", "code")
  def ids = body["recap_summaries"].map { |r| r["recording_id"] }

  test "GET recap_summaries liste les comptes rendus de la veille sans résumé, texte compris" do
    @entry.update!(minutes: "<p>On plante la haie en mars.</p>")
    @entry.rich_text_minutes.update_columns(updated_at: 1.day.ago.change(hour: 15))

    get "/api/v1/recap_summaries", headers: @auth
    assert_response :success
    assert_equal [ @recording.id ], ids
    row = body["recap_summaries"].first
    assert_equal "On plante la haie en mars.", row["minutes_text"]
    assert_equal "OA Semisto", row["title"]
    assert_nil row["current_summary"]
  end

  test "GET recap_summaries écarte l'ancien, le résumé à jour et le résumé corrigé à la main" do
    @entry.update!(minutes: "<p>Texte</p>")
    @entry.rich_text_minutes.update_columns(updated_at: 5.days.ago)
    get "/api/v1/recap_summaries", headers: @auth
    assert_empty ids

    get "/api/v1/recap_summaries", headers: @auth, params: { since: 6.days.ago.to_date.iso8601 }
    assert_equal [ @recording.id ], ids

    @entry.write_recap_summary!("Un résumé à jour.")
    get "/api/v1/recap_summaries", headers: @auth, params: { since: 6.days.ago.to_date.iso8601 }
    assert_empty ids, "résumé plus récent que le compte rendu"

    @entry.rich_text_minutes.update_columns(updated_at: 1.minute.from_now)
    get "/api/v1/recap_summaries", headers: @auth, params: { since: 6.days.ago.to_date.iso8601 }
    assert_equal [ @recording.id ], ids, "compte rendu modifié après le résumé"

    @entry.write_recap_summary_by_hand!(@organizer, "Corrigé par Michael.")
    get "/api/v1/recap_summaries", headers: @auth, params: { since: 6.days.ago.to_date.iso8601 }
    assert_empty ids, "un résumé corrigé à la main ne revient jamais"
  end

  test "GET recap_summaries : date invalide 400" do
    get "/api/v1/recap_summaries", headers: @auth, params: { since: "hier" }
    assert_response :bad_request
    assert_equal "invalid_date", code
  end

  test "PATCH recap_summary source routine écrit sans signer, refuse un résumé corrigé à la main" do
    @entry.update!(minutes: "<p>Texte</p>")
    patch "#{base}/recap_summary", headers: @auth, as: :json, params: { summary: "Premier jet.\n\nSuite.", source: "routine" }
    assert_response :success
    assert_equal "Premier jet.\n\nSuite.", @entry.reload.recap_summary
    assert_not @entry.recap_summary_by_hand?
    assert_equal [ "Premier jet.", "Suite." ], body.dig("recap_summary", "paragraphs")

    patch "#{base}/recap_summary", headers: @auth, as: :json, params: { summary: "Ma version." }
    assert_response :success
    assert @entry.reload.recap_summary_by_hand?
    assert_equal @organizer.id, @entry.recap_summary_edited_by_id

    patch "#{base}/recap_summary", headers: @auth, as: :json, params: { summary: "Écrasement.", source: "routine" }
    assert_response :conflict
    assert_equal "summary_by_hand", code
    assert_equal "Ma version.", @entry.reload.recap_summary
  end

  test "PATCH recap_summary : sans compte rendu 409, trop long 422, projet fermé 403" do
    patch "#{base}/recap_summary", headers: @auth, as: :json, params: { summary: "Rien." }
    assert_response :conflict
    assert_equal "no_minutes", code

    @entry.update!(minutes: "<p>Texte</p>")
    patch "#{base}/recap_summary", headers: @auth, as: :json, params: { summary: "a" * 1501, source: "routine" }
    assert_response :unprocessable_content
    assert_equal "summary_too_long", code

    @project.project_memberships.find_by(user: @lecteur)&.destroy
    @project.update!(access: "invite_only")
    patch "#{base}/recap_summary", headers: request_headers(@lecteur), as: :json, params: { summary: "Intrus." }
    assert_includes [ 403, 404 ], response.status
  end

  test "vider un résumé corrigé rend la main à la routine" do
    @entry.update!(minutes: "<p>Texte</p>")
    @entry.write_recap_summary_by_hand!(@organizer, "Corrigé.")
    patch "#{base}/recap_summary", headers: @auth, as: :json, params: { summary: "" }
    assert_response :success
    assert_nil @entry.reload.recap_summary
    assert @entry.write_recap_summary!("Nouveau jet.")
  end

  test "retoucher le compte rendu garde un résumé corrigé à la main, efface celui de la routine" do
    @entry.update!(minutes: "<p>Texte</p>")
    @entry.write_recap_summary!("De la routine.")
    @entry.write_minutes_by_hand!(@organizer, "<p>Texte retouché</p>")
    assert_nil @entry.reload.recap_summary

    @entry.write_recap_summary_by_hand!(@organizer, "À la main.")
    @entry.write_minutes_by_hand!(@organizer, "<p>Texte retouché encore</p>")
    assert_equal "À la main.", @entry.reload.recap_summary
  end

  test "la page de l'événement et la page du type portent le résumé" do
    type = @hub.meeting_types.create!(name: "OA")
    @entry.update!(minutes: "<p>Texte</p>", meeting_type: type)
    @entry.write_recap_summary!("Le résumé.")

    get "/api/v1/my/meetings/#{@recording.id}", headers: @auth
    assert_response :success
    assert_equal "Le résumé.", body.dig("meeting", "recap_summary", "text")
    assert body.dig("meeting", "can_edit_summary")

    get "/api/v1/meeting_types/#{type.id}", headers: @auth
    assert_response :success
    assert_equal "Le résumé.", body.dig("meeting_type", "editions", 0, "recap_summary")
  end
end
