require "test_helper"

# G1 Phase 14 (ISC-1082/1083/1087, #1172) — GOOGLE AGENDA, sans jamais appeler Google.
#
# Ce banc vérifie LE CORPS EXACT envoyé — méthode, URL, charge utile — contre un
# DOUBLE de transport, sur le patron des tests de `GoogleMeet`. Rien n'ouvre de
# socket. Cinq choses s'y prouvent, et ce sont celles que la tranche impose :
#
#   • `conferenceData` N'EST JAMAIS ÉMIS, sous aucune forme — c'est le point du
#     renversement de doctrine : le lien Meet existe déjà, il se recopie, il ne
#     se redemande pas ;
#   • LA BASCULE ÉTEINTE N'ÉMET RIEN — ni appel, ni job ;
#   • LE FUSEAU tient sous `TZ=UTC` (le piège du conteneur de production) ;
#   • L'IDEMPOTENCE : deux poussées, UN événement Google ;
#   • UN REFUS DE GOOGLE donne un message lisible qui dit quoi refaire, et NE
#     FUIT JAMAIS un secret.
class GoogleCalendarTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  CLIENT_ID = "1234567890-abcdefg.apps.googleusercontent.com".freeze
  CLIENT_SECRET = "GOCSPX-un-secret-de-client-oauth".freeze
  REFRESH_TOKEN = "1//04-un-jeton-de-rafraichissement-tres-long".freeze
  EVENTS = "https://www.googleapis.com/calendar/v3/calendars/primary/events".freeze

  setup do
    GoogleMeet::TokenCache.reset!
    @organizer = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination Google", kind: "circle",
                               creator: @organizer, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
  end

  teardown { GoogleMeet::TokenCache.reset! }

  # ── L'absence, nommément ────────────────────────────────────────────────────

  test "sans identifiants : indisponible, et la liste NOMME les variables de Meet" do
    without_configuration do
      assert_not GoogleCalendar::Config.available?
      missing = GoogleCalendar::Config.missing
      assert_equal 3, missing.size
      # Les noms sont ceux de Meet, DÉLIBÉRÉMENT : c'est la même configuration,
      # et envoyer chercher `GOOGLE_CALENDAR_CLIENT_ID` enverrait chercher une
      # variable qui n'existe pas en production.
      assert_match(/GOOGLE_MEET_CLIENT_ID/, missing[0])
      assert_match(/GOOGLE_MEET_REFRESH_TOKEN/, missing[2])
    end
  end

  test "sans configuration, la poussée refuse en nommant le manque — jamais une trace nue" do
    entry = evenement!
    turn_on!
    without_configuration do
      error = assert_raises(GoogleCalendar::NotConfigured) { GoogleCalendar.pousser!(entry) }
      assert_match(/GOOGLE_MEET_CLIENT_ID/, error.missing.first)
      assert_match(/pas configuré/, error.message)
    end
  end

  # ── LA BASCULE : éteinte, RIEN ne part ──────────────────────────────────────

  test "bascule éteinte : aucun appel à Google, et le refus le dit" do
    entry = evenement!
    with_credentials do
      double = TransportDouble.new
      assert_raises(GoogleCalendar::Disabled) { GoogleCalendar.pousser!(entry, client: client(double)) }
      assert_empty double.appels, "bascule éteinte, aucune socket ne doit même être envisagée"
    end
    assert_nil entry.reload.google_event_id
  end

  test "bascule éteinte : le modèle n'enfile même pas de job" do
    entry = evenement!
    assert_no_enqueued_jobs only: GoogleCalendarSyncJob do
      entry.update!(location: "Les 4 Sources — grande salle")
    end
  end

  test "bascule allumée : la modification d'un champ du miroir enfile la poussée" do
    entry = evenement!
    turn_on!
    assert_enqueued_with(job: GoogleCalendarSyncJob, args: [ "push", entry.id ]) do
      entry.update!(location: "Les 4 Sources — grange")
    end
  end

  # ── LE CORPS EXACT ──────────────────────────────────────────────────────────

  test "création : POST sur /events avec sendUpdates=all, et le corps attendu" do
    entry = evenement!(location: "Les 4 Sources — grande salle")
    entry.designate_participants!([ @participant.id ])
    entry.designate_organizers!([ @organizer.id ])
    turn_on!

    double = TransportDouble.new
    with_credentials do
      GoogleCalendar.pousser!(entry, client: client(double))
      assert_equal "synced", entry.reload.google_sync_state
    end

    token = double.appels.first
    assert_equal :form, token[:type]
    assert_equal "refresh_token", token[:params]["grant_type"]

    call = double.appels.second
    assert_equal :post, call[:type]
    assert_equal "#{EVENTS}?sendUpdates=all", call[:url]
    assert_equal "un-jeton-daccès", call[:bearer]

    body = call[:body]
    assert_equal "Semisto Day — automne", body["summary"]
    assert_equal "Les 4 Sources — grande salle", body["location"]
    assert_equal "confirmed", body["status"]
    assert_equal false, body["guestsCanModify"]
    assert_equal false, body["guestsCanInviteOthers"]
    addresses = body["attendees"].map { |a| a["email"] }.sort
    assert_equal [ @organizer.email_address, @participant.email_address ].sort, addresses

    assert_equal "google-event-1", entry.reload.google_event_id
  end

  # LE test du renversement : on emprunte l'API Calendar, mais on ne lui demande
  # JAMAIS un second lien de visio. Le lien Meet existe déjà et se recopie.
  test "jamais de conferenceData, sous aucune forme — le lien Meet ne se redemande pas" do
    entry = evenement!(location: "https://meet.google.com/abc-defg-hij")
    turn_on!

    double = TransportDouble.new
    with_credentials { GoogleCalendar.pousser!(entry, client: client(double)) }

    writings = double.appels.reject { |a| a[:type] == :form }
    assert writings.any?, "il faut bien qu'un appel ait eu lieu pour que l'absence prouve quelque chose"
    writings.each do |call|
      assert_not call[:body].key?("conferenceData"), "conferenceData est interdit dans cette tranche"
      assert_no_match(/conferenceData|createRequest/, call[:body].to_json)
      assert_no_match(/conferenceDataVersion/, call[:url])
    end
    # Et le lien existant est bien REPRIS — dans le lieu et rappelé en description.
    body = writings.first[:body]
    assert_equal "https://meet.google.com/abc-defg-hij", body["location"]
    assert_match(%r{Visio : https://meet\.google\.com/abc-defg-hij}, body["description"])
  end

  # ── LE FUSEAU (le piège du projet) ──────────────────────────────────────────

  test "9 h à Bruxelles poussé depuis TZ=UTC part bien en +02:00" do
    entry = nil
    Time.use_zone("Europe/Brussels") do
      entry = evenement!(starts_at: Time.zone.parse("2026-09-09 09:00"),
                         ends_at: Time.zone.parse("2026-09-09 11:00"))
    end
    turn_on!

    double = TransportDouble.new
    in_tz("UTC") do
      with_credentials { GoogleCalendar.pousser!(entry, client: client(double)) }
    end

    body = double.appels.second[:body]
    assert_equal "2026-09-09T09:00:00+02:00", body.dig("start", "dateTime")
    assert_equal "2026-09-09T11:00:00+02:00", body.dig("end", "dateTime")
    assert_equal "Europe/Brussels", body.dig("start", "timeZone")
  end

  test "journée entière : des dates, et une fin EXCLUSIVE" do
    entry = nil
    Time.use_zone("Europe/Brussels") do
      entry = evenement!(starts_at: Time.zone.parse("2026-09-09 00:00"), ends_at: nil, all_day: true)
    end
    turn_on!

    double = TransportDouble.new
    in_tz("UTC") { with_credentials { GoogleCalendar.pousser!(entry, client: client(double)) } }

    body = double.appels.second[:body]
    assert_equal "2026-09-09", body.dig("start", "date")
    assert_equal "2026-09-10", body.dig("end", "date"), "Google veut une fin exclusive : +1 jour"
    assert_nil body.dig("start", "dateTime")
  end

  # ── IDEMPOTENCE ─────────────────────────────────────────────────────────────

  test "deux poussées : UN événement Google, la seconde est un PATCH" do
    entry = evenement!
    turn_on!
    double = TransportDouble.new

    with_credentials do
      c = client(double)
      GoogleCalendar.pousser!(entry, client: c)
      GoogleCalendar.pousser!(entry.reload, client: c)
    end

    assert_equal 1, double.appels.count { |a| a[:type] == :post }, "une seule création"
    patch = double.appels.select { |a| a[:type] == :patch }
    assert_equal 1, patch.size
    assert_equal "#{EVENTS}/google-event-1?sendUpdates=all", patch.first[:url]
    assert_equal "google-event-1", entry.reload.google_event_id
  end

  # 2026-11-11, Michael : « je reçois plusieurs invitations ». A creation
  # enqueues several pushes at once; each job holds its OWN copy of the entry,
  # loaded before the first push wrote `google_event_id`. The second one must
  # still PATCH the first event, never POST a second one.
  test "deux poussées sur des copies périmées : UN seul événement Google" do
    entry = evenement!
    turn_on!
    a_copy = ScheduleEntry.find(entry.id)
    b_copy = ScheduleEntry.find(entry.id)
    double = TransportDouble.new

    with_credentials do
      c = client(double)
      GoogleCalendar.pousser!(a_copy, client: c)
      GoogleCalendar.pousser!(b_copy, client: c)
    end

    assert_equal 1, double.appels.count { |a| a[:type] == :post }, "une seule création, donc une seule invitation"
    assert_equal 1, double.appels.count { |a| a[:type] == :patch }
  end

  test "le miroir automatique saute un PATCH identique, le renvoi manuel jamais" do
    entry = evenement!
    turn_on!
    double = TransportDouble.new

    with_memory_cache do
      with_credentials do
        c = client(double)
        GoogleCalendar.pousser!(entry, client: c, skip_unchanged: true)
        GoogleCalendar.pousser!(entry.reload, client: c, skip_unchanged: true)
        assert_equal 0, double.appels.count { |a| a[:type] == :patch }, "rien n'a changé : aucune mise à jour envoyée aux invités"

        entry.update_columns(location: "Les 4 Sources, grange")
        GoogleCalendar.pousser!(entry.reload, client: c, skip_unchanged: true)
        assert_equal 1, double.appels.count { |a| a[:type] == :patch }, "le lieu a changé : la mise à jour part"

        GoogleCalendar.pousser!(entry.reload, client: c)
        assert_equal 2, double.appels.count { |a| a[:type] == :patch }, "le renvoi manuel force toujours"
      end
    end
    assert_equal 1, double.appels.count { |a| a[:type] == :post }
  end

  test "une poussée à la fois par événement : la clé de concurrence nomme l'entrée" do
    assert_equal "google-calendar-42", GoogleCalendarSyncJob.concurrency_key_for([ "push", 42 ])
    assert_equal "google-calendar-abc",
                 GoogleCalendarSyncJob.concurrency_key_for([ "delete", nil, { hub_id: 1, google_event_id: "abc" } ])
  end

  # ── ANNULATION, SUPPRESSION ─────────────────────────────────────────────────

  test "annuler : un PATCH status cancelled, et rien d'autre" do
    entry = evenement!
    turn_on!
    double = TransportDouble.new
    with_credentials do
      c = client(double)
      GoogleCalendar.pousser!(entry, client: c)
      GoogleCalendar.annuler!(entry.reload, client: c)
    end

    patch = double.appels.select { |a| a[:type] == :patch }.last
    assert_equal({ "status" => "cancelled" }, patch[:body])
  end

  test "supprimer : un DELETE, et l'identifiant est oublié" do
    entry = evenement!
    turn_on!
    double = TransportDouble.new
    with_credentials do
      c = client(double)
      GoogleCalendar.pousser!(entry, client: c)
      GoogleCalendar.supprimer!(entry.reload, client: c)
    end

    deletion = double.appels.select { |a| a[:type] == :delete }
    assert_equal 1, deletion.size
    assert_equal "#{EVENTS}/google-event-1?sendUpdates=all", deletion.first[:url]
    assert_nil entry.reload.google_event_id, "oublier l'identifiant : une restauration recréera un événement neuf"
  end

  test "supprimer un événement que Google ne connaît plus n'est pas une erreur" do
    entry = evenement!
    turn_on!
    entry.update_columns(google_event_id: "deja-parti")
    double = TransportDouble.new(erreur: GoogleCalendar::ApiError.new("404 Not Found", code: "notFound"))
    with_credentials { assert GoogleCalendar.supprimer!(entry, client: client(double)) }
  end

  # ── QUI EST INVITÉ, ET QUI NE L'EST JAMAIS (ISC-1087) ───────────────────────

  test "la personne qui a créé l'événement reste invitée, mais a déjà accepté" do
    entry = evenement!
    other = User.create!(email_address: "invitee@exemple.test", password: "password", full_name: "Invitée")
    Membership.create!(hub: @hub, user: other, role: "member")
    ScheduleEntryParticipant.create!(schedule_entry: entry, user: @organizer)
    ScheduleEntryParticipant.create!(schedule_entry: entry, user: other)

    guests = GoogleCalendar::Payload.for(entry.reload)["attendees"].index_by { |a| a["email"] }
    assert_equal "accepted", guests.fetch(@organizer.email_address)["responseStatus"]
    assert_nil guests.fetch(other.email_address)["responseStatus"]
  end

  test "aucune adresse d'un AUTRE hub ne peut entrer dans les attendees" do
    foreign = User.create!(email_address: "ailleurs@exemple.test", password: "password", full_name: "Ailleurs")
    Membership.create!(hub: hubs(:catalunya), user: foreign, role: "member")

    entry = evenement!
    # On force la relation SANS passer par `designate_participants!` : c'est
    # exactement le scénario d'un enregistrement forgé ou d'un import bâclé, et
    # c'est là que le filtre du payload doit tenir tout seul.
    ScheduleEntryParticipant.create!(schedule_entry: entry, user: foreign)

    addresses = GoogleCalendar::Payload.for(entry.reload)["attendees"].map { |a| a["email"] }
    assert_not_includes addresses, foreign.email_address
  end

  test "Nova n'est jamais invitée, et un compte sans e-mail est SAUTÉ sans faire échouer le push" do
    nova = User.nova
    Membership.find_or_create_by!(hub: @hub, user: nova) { |m| m.role = "member" }
    muted = User.create!(email_address: "muet@exemple.test", password: "password", full_name: "Sans Adresse")
    Membership.create!(hub: @hub, user: muted, role: "member")
    muted.update_columns(email_address: "")

    entry = evenement!
    ScheduleEntryParticipant.create!(schedule_entry: entry, user: nova)
    ScheduleEntryParticipant.create!(schedule_entry: entry, user: muted)
    entry.designate_organizers!([ @organizer.id ])

    turn_on!
    double = TransportDouble.new
    with_credentials { GoogleCalendar.pousser!(entry.reload, client: client(double)) }

    addresses = double.appels.second[:body]["attendees"].map { |a| a["email"] }
    assert_equal [ @organizer.email_address ], addresses
    assert_equal "google-event-1", entry.reload.google_event_id, "le push a bien abouti malgré l'invité muet"
  end

  # ── LES SÉRIES ──────────────────────────────────────────────────────────────

  test "le PARENT d'une série n'est jamais poussé — une occurrence par instance" do
    series = evenement!(recurrence: "weekly", recurrence_role: "series")
    turn_on!
    double = TransportDouble.new
    with_credentials { assert_nil GoogleCalendar.pousser!(series, client: client(double)) }
    assert_empty double.appels
    assert_nil series.reload.google_event_id
  end

  # ── LES REFUS DE GOOGLE ─────────────────────────────────────────────────────

  test "scope insuffisant : le message nomme le scope à redemander ET le piège du remplacement" do
    entry = evenement!
    turn_on!
    double = TransportDouble.new(
      erreur: GoogleCalendar::ApiError.new("403 Request had insufficient authentication scopes.",
                                           code: "ACCESS_TOKEN_SCOPE_INSUFFICIENT")
    )
    with_credentials do
      error = assert_raises(GoogleCalendar::ApiError) { GoogleCalendar.pousser!(entry, client: client(double)) }
      assert_match(%r{https://www\.googleapis\.com/auth/calendar\.events}, error.message)
      assert_match(/remplace l'autorisation/, error.message)
      assert_match(/API Calendar est activée/, error.message)
      assert_equal "failed", entry.reload.google_sync_state, "l'échec est ÉCRIT, pas avalé"
    end
    assert entry.reload.google_sync_error.present?
  end

  test "invalid_grant : un message qui dit quoi refaire, pas un slug anglais" do
    entry = evenement!
    turn_on!
    double = TransportDouble.new(
      erreur: GoogleCalendar::ApiError.new("400 Token has been expired or revoked.", code: "invalid_grant")
    )
    with_credentials do
      error = assert_raises(GoogleCalendar::ApiError) { GoogleCalendar.pousser!(entry, client: client(double)) }
      assert_match(/n'est plus valable/, error.message)
      assert_match(%r{Plans/GoogleMeet\.md}, error.message)
    end
  end

  # LE test de fuite : même si Google (ou un intermédiaire) recopiait nos secrets
  # dans son corps d'erreur, ils ne peuvent pas ressortir — le caviardage est à
  # la racine de `GoogleCalendar::Error`, pas dans les appelants.
  test "aucun secret ne sort d'un message d'erreur, même recopié par Google" do
    entry = evenement!
    turn_on!
    double = TransportDouble.new(
      erreur: GoogleCalendar::ApiError.new(
        "400 client_secret=#{CLIENT_SECRET} refresh_token=#{REFRESH_TOKEN} invalide", code: "invalid_grant"
      )
    )
    with_credentials do
      error = assert_raises(GoogleCalendar::ApiError) { GoogleCalendar.pousser!(entry, client: client(double)) }
      assert_no_match(/#{Regexp.escape(CLIENT_SECRET)}/, error.message)
      assert_no_match(/#{Regexp.escape(REFRESH_TOKEN)}/, error.message)
      assert_match(/secret caviardé/, error.message)
    end
    assert_no_match(/#{Regexp.escape(REFRESH_TOKEN)}/, entry.reload.google_sync_error.to_s)
  end

  test "le jeton d'accès est PARTAGÉ avec Meet : deux poussées, un seul échange" do
    entry = evenement!
    other = evenement!(title: "Chantier d'octobre")
    turn_on!
    double = TransportDouble.new
    with_credentials do
      c = client(double)
      GoogleCalendar.pousser!(entry, client: c)
      GoogleCalendar.pousser!(other, client: c)
    end
    assert_equal 1, double.appels.count { |a| a[:type] == :form }
    assert_equal GoogleMeet::Config.fingerprint, GoogleCalendar::Config.fingerprint
  end

  private

  def client(double) = GoogleCalendar::Client.new(transport: double)

  def with_memory_cache
    before = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = before
  end

  def turn_on! = GoogleCalendarSync.store!(@hub, true)

  def evenement!(title: "Semisto Day — automne", **attrs)
    recording = Recording.compose!(
      bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new({ starts_at: 2.days.from_now }.merge(attrs)),
      title: title
    )
    recording.recordable
  end

  # Le transport DOUBLÉ : il enregistre la MÉTHODE, l'URL et le CORPS EXACT de
  # chaque appel, et rend ce que Google rendrait. Aucune socket n'est ouverte.
  class TransportDouble
    attr_reader :appels

    def initialize(erreur: nil, token: "un-jeton-daccès", expires_in: 3599, event_id: "google-event-1")
      @appels = []
      @error_message = erreur
      @token = token
      @expires_in = expires_in
      @event_id = event_id
    end

    def post_form(url, params)
      @appels << { type: :form, url: url, params: params }
      { "access_token" => @token, "expires_in" => @expires_in }
    end

    def post_json(url, body, bearer:)
      @appels << { type: :post, url: url, body: body, bearer: bearer }
      raise @error_message if @error_message

      { "id" => @event_id }
    end

    def patch_json(url, body, bearer:)
      @appels << { type: :patch, url: url, body: body, bearer: bearer }
      raise @error_message if @error_message

      { "id" => @event_id }
    end

    def delete(url, bearer:)
      @appels << { type: :delete, url: url, bearer: bearer }
      raise @error_message if @error_message

      {}
    end
  end

  # Une configuration PRÉSENTE, posée exactement comme le mode d'emploi le dit :
  # les trois variables de Meet. Rien n'est stubé côté `Config` — ce test prouve
  # donc aussi que `Plans/GoogleCalendar.md` nomme bien les variables que le code
  # va chercher.
  def with_credentials(extra = {}, &block)
    with_env({ "GOOGLE_MEET_CLIENT_ID" => CLIENT_ID,
               "GOOGLE_MEET_CLIENT_SECRET" => CLIENT_SECRET,
               "GOOGLE_MEET_REFRESH_TOKEN" => REFRESH_TOKEN }.merge(extra), &block)
  end

  def without_configuration(&block)
    with_env({ "GOOGLE_MEET_CLIENT_ID" => nil,
               "GOOGLE_MEET_CLIENT_SECRET" => nil,
               "GOOGLE_MEET_REFRESH_TOKEN" => nil }, &block)
  end

  def with_env(values)
    before = values.keys.index_with { |key| ENV[key] }
    values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    GoogleMeet::TokenCache.reset!
    yield
  ensure
    before.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    GoogleMeet::TokenCache.reset!
  end

  # Le fuseau du PROCESSUS, pas celui de Rails : c'est exactement la différence
  # que le conteneur de production fait vivre (`TZ=UTC`), et celle que
  # `Date#to_time` ferait payer.
  def in_tz(zone)
    before = ENV["TZ"]
    ENV["TZ"] = zone
    yield
  ensure
    ENV["TZ"] = before
  end
end
