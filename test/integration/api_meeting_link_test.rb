require "test_helper"

# T9 Réunions (ISC-821/822, #997) — LE LIEN DE VISIO PAR L'API.
#
# La garde organisateur vit au modèle : un jeton ne la contourne pas, il reçoit
# le même refus que l'écran (403). Et l'absence de configuration Google se lit
# depuis l'API — 503 avec la liste NOMMÉE de ce qui manque : c'est ce qui permet
# de diagnostiquer la prod en une seule requête, sans fouiller les logs.
# Google est toujours doublé — aucun appel réseau.
class ApiMeetingLinkTest < ActionDispatch::IntegrationTest
  MEET = "https://meet.google.com/abc-defg-hij".freeze

  setup do
    @organisateur = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organisateur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now,
                                                                  location: "Les 4 Sources — grande salle"),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organisateur.id ])
  end

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "un jeton de non-organisateur obtient aussi le lien (2026-11-03)" do
    avec_google do
      post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@participant)
    end
    assert_response :success
    assert_equal MEET, @entry.reload.meeting_url
  end

  test "un jeton d'organisateur obtient le lien, et le recording sérialisé le porte" do
    avec_google do
      post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@organisateur)
    end
    assert_response :success
    assert_equal MEET, @entry.reload.meeting_url
    event = JSON.parse(response.body).dig("recording", "event")
    assert_match(/#{Regexp.escape(MEET)}/, event["location"].to_s)
    # ISC-822 — le lien de visio se LIT par jeton, sans avoir à réextraire une
    # URL d'un champ de texte libre côté client.
    assert_equal MEET, event["meeting_url"]
  end

  test "un second appel reçoit 422 meeting_link_exists — jamais deux portes" do
    avec_google do
      post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@organisateur)
      assert_response :success
      post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@organisateur)
    end
    assert_response :unprocessable_content
    assert_equal "meeting_link_exists", JSON.parse(response.body).dig("error", "code")
    assert_equal MEET, @entry.reload.meeting_url
  end

  test "force=true est l'intention explicite : le lien est REMPLACÉ, pas doublé" do
    @entry.update!(location: "Salle du bas · https://meet.google.com/deja-la-xxx")
    avec_google do
      post "/api/v1/recordings/#{@recording.id}/meeting_link", params: { force: true },
           headers: auth(@organisateur)
    end
    assert_response :success
    assert_equal "Salle du bas · #{MEET}", @entry.reload.location
  end

  test "force=true par quelqu'un qui n'organise pas : 403 organizers_only, la salle reste la même" do
    ancien = "Salle du bas · https://meet.google.com/deja-lax-xxx"
    @entry.update!(location: ancien)
    avec_google do
      post "/api/v1/recordings/#{@recording.id}/meeting_link", params: { force: true }, headers: auth(@participant)
    end
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_equal ancien, @entry.reload.location
  end

  test "force=true par un·e admin du hub qui n'organise pas : la salle est remplacée" do
    admin = User.create!(email_address: "admin-visio@exemple.org", password: "secret123!", first_name: "Admin", last_name: "Fictive")
    Membership.create!(user: admin, hub: @hub, role: "admin")
    @entry.update!(location: "https://meet.google.com/deja-lax-xxx")
    avec_google do
      post "/api/v1/recordings/#{@recording.id}/meeting_link", params: { force: true }, headers: auth(admin)
    end
    assert_response :success
    assert_equal MEET, @entry.reload.meeting_url
  end

  test "au-delà de 10 liens en 10 minutes par personne : 429 nommé, en français" do
    GoogleMeet::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    avec_google do
      10.times do
        @entry.reload.update!(location: "Les 4 Sources")
        post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@organisateur)
        assert_response :success
      end
      @entry.reload.update!(location: "Les 4 Sources")
      post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@organisateur)
      assert_response :too_many_requests
      corps = JSON.parse(response.body)
      assert_equal "rate_limited", corps.dig("error", "code")
      assert_equal "Trop de liens de visio demandés d'affilée. Réessaie dans quelques minutes.", corps.dig("error", "message")
      post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@participant)
      assert_response :success, "la limite est par personne"
    end
  ensure
    GoogleMeet::Cadence.backend = nil
  end

  test "Google pas configuré : 503, et la liste NOMME ce qui manque" do
    stub_singleton(GoogleMeet, :creer_espace!, -> { raise GoogleMeet::NotConfigured, [ "jeton de rafraîchissement (GOOGLE_MEET_REFRESH_TOKEN)" ] }) do
      post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@organisateur)
    end
    assert_response :service_unavailable
    corps = JSON.parse(response.body)
    assert_equal "google_meet_unavailable", corps.dig("error", "code")
    assert_match(/GOOGLE_MEET_REFRESH_TOKEN/, corps.dig("error", "missing").first)
    assert_nil @entry.reload.meeting_url
  end

  test "Google refuse : 502 avec SA raison, jamais un secret" do
    stub_singleton(GoogleMeet, :creer_espace!, -> { raise GoogleMeet::ApiError, "403 Domain-wide delegation not granted" }) do
      post "/api/v1/recordings/#{@recording.id}/meeting_link", headers: auth(@organisateur)
    end
    assert_response :bad_gateway
    corps = JSON.parse(response.body)
    assert_equal "google_meet_error", corps.dig("error", "code")
    assert_match(/delegation not granted/, corps.dig("error", "reason"))
    assert_no_match(/PRIVATE KEY/, response.body)
  end

  test "sur un recording qui n'est pas un événement, le refus est nommé" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @organisateur).root_recording
    avec_google do
      post "/api/v1/recordings/#{board.id}/meeting_link", headers: auth(@organisateur)
    end
    assert_response :unprocessable_content
    assert_equal "schedule_entry_only", JSON.parse(response.body).dig("error", "code")
  end

  test "sans jeton, rien" do
    post "/api/v1/recordings/#{@recording.id}/meeting_link"
    assert_response :unauthorized
  end

  test "le geste est déclaré dans l'OpenAPI servi" do
    get "/api/v1/openapi", headers: auth(@organisateur)
    assert_response :success
    chemin = JSON.parse(response.body).dig("paths", "/recordings/{id}/meeting_link", "post")
    assert chemin.present?, "le lien de visio doit être documenté dans l'OpenAPI"
    assert_match(/Anyone who can see the event/, chemin["summary"])
  end

  private

  def avec_google(url = MEET, &block)
    stub_singleton(GoogleMeet, :creer_espace!, -> { url }, &block)
  end
end
