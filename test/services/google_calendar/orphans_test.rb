require "test_helper"

# Le ménage des événements Google orphelins (2026-12-16) : les doublons laissés
# dans l'agenda `google@semisto.org` que plus aucune fiche ne tient. Aucun appel
# à Google : un client doublé rend la liste et note les suppressions.
class GoogleCalendarOrphansTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Agenda Google", kind: "circle",
                               creator: @user, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
  end

  test "garde l'événement tenu par sa fiche, retire ses doublons, ne touche pas aux inconnus" do
    record = evenement!("Semisto Day")
    record.recordable.update_columns(google_event_id: "bon")
    discarded = evenement!("Les lundis")
    discarded.recordable.update_columns(google_event_id: "lundi-tenu")
    discarded.update_columns(status: "trashed")

    client = ClientDouble.new([
      google("bon", record), google("doublon-1", record), google("doublon-2", record),
      google("lundi-tenu", discarded), google("lundi-doublon", discarded),
      google("perdu", nil, permalink: "https://my.semisto.org/schedule_entries/999999"),
      google("a-la-main", nil),
      google("invitation", record, own: false)
    ])
    household = GoogleCalendar::Orphans.new(client: client)
    verdicts = household.findings.to_h { |f| [ f.event_id, f.verdict ] }

    assert_equal :keep, verdicts["bon"]
    assert_equal :keep, verdicts["lundi-tenu"], "l'identifiant d'une fiche, même jetée, n'est jamais un orphelin"
    assert_equal :orphan, verdicts["doublon-1"]
    assert_equal :orphan, verdicts["doublon-2"]
    assert_equal :orphan, verdicts["lundi-doublon"]
    assert_equal :orphan, verdicts["perdu"]
    assert_equal :unknown, verdicts["a-la-main"], "sans permalien, on n'y touche pas"
    assert_equal :unknown, verdicts["invitation"], "une invitation reçue n'est pas à nous"
    assert_match(/doublon de la fiche #{record.id}/, household.findings.find { |f| f.event_id == "doublon-1" }.reason)
    assert_match(/corbeille/, household.findings.find { |f| f.event_id == "lundi-doublon" }.reason)
    assert_match(/supprimée/, household.findings.find { |f| f.event_id == "perdu" }.reason)

    assert_equal 4, household.delete!
    assert_equal [ [ "doublon-1", false ], [ "doublon-2", false ], [ "lundi-doublon", false ], [ "perdu", false ] ],
                 client.supprimes.sort
  end

  test "la suppression d'un orphelin est silencieuse par défaut : sendUpdates=none" do
    double = TransportDouble.new
    avec_identifiants do
      client = GoogleCalendar::Client.new(transport: double)
      client.supprimer!("abc", notify: false)
      client.supprimer!("def")
    end
    urls = double.appels.select { |a| a[:type] == :delete }.map { |a| a[:url] }
    assert_match(/abc\?sendUpdates=none\z/, urls[0])
    assert_match(/def\?sendUpdates=all\z/, urls[1], "le miroir, lui, prévient toujours les invités")
  end

  test "la liste suit les pages de Google" do
    double = TransportDouble.new(pages: [
      { "items" => [ { "id" => "a" } ], "nextPageToken" => "p2" },
      { "items" => [ { "id" => "b" } ] }
    ])
    events = avec_identifiants do
      GoogleCalendar::Client.new(transport: double).list(since: Time.zone.parse("2026-12-16 00:00"))
    end
    assert_equal %w[a b], events.map { |e| e["id"] }
    gets = double.appels.select { |a| a[:type] == :get }
    assert_match(/singleEvents=true/, gets[0][:url])
    assert_match(/pageToken=p2/, gets[1][:url])
  end

  private

  def evenement!(title)
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: 2.days.from_now), title: title)
  end

  def google(id, recording, permalink: nil, own: true)
    link = permalink || (recording && "https://my.semisto.org/schedule_entries/#{recording.id}")
    { "id" => id, "summary" => recording&.title || "Rendez-vous",
      "description" => [ "Des notes", (link && "Dans My Semisto : #{link}") ].compact.join("\n\n"),
      "organizer" => { "email" => "google@semisto.org", "self" => own },
      "start" => { "dateTime" => "2026-12-18T09:30:00+01:00" } }
  end

  class ClientDouble
    attr_reader :supprimes

    def initialize(events)
      @events = events
      @supprimes = []
    end

    def list(since:) = @events

    def supprimer!(id, notify: true)
      @supprimes << [ id, notify ]
      true
    end
  end

  class TransportDouble
    attr_reader :appels

    def initialize(pages: [])
      @appels = []
      @pages = pages
    end

    def post_form(url, params)
      @appels << { type: :form, url: url }
      { "access_token" => "jeton", "expires_in" => 3599 }
    end

    def get_json(url, bearer:)
      @appels << { type: :get, url: url }
      @pages.shift || {}
    end

    def delete(url, bearer:)
      @appels << { type: :delete, url: url }
      {}
    end
  end

  def avec_identifiants
    keys = %w[GOOGLE_MEET_CLIENT_ID GOOGLE_MEET_CLIENT_SECRET GOOGLE_MEET_REFRESH_TOKEN]
    before = keys.index_with { |c| ENV[c] }
    keys.each { |c| ENV[c] = "valeur-de-test-#{c.downcase}" }
    GoogleMeet::TokenCache.reset!
    yield
  ensure
    before.each { |c, v| v.nil? ? ENV.delete(c) : ENV[c] = v }
    GoogleMeet::TokenCache.reset!
  end
end
