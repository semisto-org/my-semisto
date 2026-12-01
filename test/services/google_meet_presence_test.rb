require "test_helper"

# 2026-10-28 (Michael) — « combien de personnes sont en ligne sur le Google
# Meet ? ». Sans jamais appeler Google : un double de transport rend ce que
# l'API Meet rendrait.
class GoogleMeetPresenceTest < ActiveSupport::TestCase
  IDENTIFIANTS = { "GOOGLE_MEET_CLIENT_ID" => "1234-abc.apps.googleusercontent.com",
                   "GOOGLE_MEET_CLIENT_SECRET" => "GOCSPX-secret",
                   "GOOGLE_MEET_REFRESH_TOKEN" => "1//04-jeton" }.freeze

  setup { GoogleMeet::TokenCache.reset! }
  teardown { GoogleMeet::TokenCache.reset! }

  test "le code de réunion se lit dans un lien Google Meet, et dans lui seul" do
    assert_equal "abc-defg-hij", GoogleMeet.meeting_code("https://meet.google.com/abc-defg-hij")
    assert_equal "abc-defg-hij", GoogleMeet.meeting_code("https://meet.google.com/ABC-defg-hij?authuser=1")
    assert_nil GoogleMeet.meeting_code("https://zoom.us/j/123456")
    assert_nil GoogleMeet.meeting_code("https://meet.google.com/lookup/xyz")
    assert_nil GoogleMeet.meeting_code(nil)
  end

  test "conférence en cours : on compte les participants qui ne sont pas sortis, toutes pages" do
    avec_env(IDENTIFIANTS) do
      double = TransportDouble.new(
        conferences: [ { "name" => "conferenceRecords/conf-1" } ],
        pages: [ { "participants" => [ {}, {} ], "nextPageToken" => "p2" }, { "participants" => [ {} ] } ]
      )
      assert_equal 3, GoogleMeet::Client.new(transport: double).participants_en_ligne("abc-defg-hij")

      liste = double.lectures.first
      assert_equal "https://meet.googleapis.com/v2/conferenceRecords", liste[:url]
      assert_equal %(space.meeting_code = "abc-defg-hij" AND end_time IS NULL), liste[:params][:filter]
      assert_equal "un-jeton", liste[:bearer]

      participants = double.lectures.second
      assert_equal "https://meet.googleapis.com/v2/conferenceRecords/conf-1/participants", participants[:url]
      assert_equal "latest_end_time IS NULL", participants[:params][:filter]
      assert_equal "p2", double.lectures.third[:params][:pageToken]
    end
  end

  test "aucune conférence en cours : zéro, sans lire de participants" do
    avec_env(IDENTIFIANTS) do
      double = TransportDouble.new(conferences: [])
      assert_equal 0, GoogleMeet::Client.new(transport: double).participants_en_ligne("abc-defg-hij")
      assert_equal 1, double.lectures.size
    end
  end

  test "la façade rend nil quand Google refuse, sans lever, et nil sans configuration" do
    avec_env(IDENTIFIANTS) do
      erreur = ->(_code) { raise GoogleMeet::ApiError.new("403 nope", code: "PERMISSION_DENIED") }
      stub_singleton_instance(GoogleMeet::Client, :participants_en_ligne, erreur) do
        assert_nil GoogleMeet.presents("https://meet.google.com/abc-defg-hij")
      end
    end
    avec_env(IDENTIFIANTS.keys.index_with { nil }) do
      assert_nil GoogleMeet.presents("https://meet.google.com/abc-defg-hij")
    end
    assert_nil GoogleMeet.presents("https://zoom.us/j/1")
  end

  test "le créneau : 15 min avant, pendant, 30 min après ; jamais annulé ni terminé ni hors Meet" do
    debut = Time.zone.parse("2026-10-28 10:00")
    entry = ScheduleEntry.new(starts_at: debut, ends_at: debut + 1.hour, location: "https://meet.google.com/abc-defg-hij")

    assert_not entry.meet_presence_window?(debut - 16.minutes)
    assert entry.meet_presence_window?(debut - 14.minutes)
    assert entry.meet_presence_window?(debut + 30.minutes)
    assert entry.meet_presence_window?(debut + 1.hour + 29.minutes)
    assert_not entry.meet_presence_window?(debut + 1.hour + 31.minutes)

    entry.meeting_started_at = debut - 2.hours
    assert entry.meet_presence_window?(debut + 5.hours), "réunion démarrée : on compte, quelle que soit l'heure"
    entry.meeting_ended_at = debut
    assert_not entry.meet_presence_window?(debut + 10.minutes), "réunion terminée : plus de pastille"

    zoom = ScheduleEntry.new(starts_at: debut, ends_at: debut + 1.hour, location: "https://zoom.us/j/1")
    assert_not zoom.meet_presence_window?(debut + 10.minutes)
  end

  private

  class TransportDouble
    attr_reader :lectures

    def initialize(conferences: [], pages: [])
      @conferences = conferences
      @pages = pages.dup
      @lectures = []
    end

    def post_form(_url, _params) = { "access_token" => "un-jeton", "expires_in" => 3599 }

    def get_json(url, params = {}, bearer:)
      @lectures << { url: url, params: params, bearer: bearer }
      return { "conferenceRecords" => @conferences } if url.end_with?("/conferenceRecords")

      @pages.shift || {}
    end
  end

  def stub_singleton_instance(klass, name, impl)
    original = klass.instance_method(name)
    klass.send(:define_method, name) { |*args| impl.call(*args) }
    yield
  ensure
    klass.send(:define_method, name, original)
  end

  def avec_env(valeurs)
    avant = valeurs.keys.index_with { |cle| ENV[cle] }
    valeurs.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
    yield
  ensure
    avant.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
  end
end
