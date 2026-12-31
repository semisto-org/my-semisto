require "test_helper"

# ISC-263/264/265 + ISC-280/283 — portail My Semisto, volet lecture Academy :
# Accueil (compteurs + états vides), liste en 3 sections, fiche activité (session
# vedette, countdown, infos pratiques) et — surtout — la résolution d'accès
# member-scopée CROSS-HUB, prouvée par des participations dans deux hubs. Les
# droits sont enforced au niveau modèle (MySemisto::AccessibleActivities) : une
# activité non accessible renvoie 404 (jamais 403).
class MySemistoAcademyTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @member    = members(:one_member) # one@example.com
    @stranger  = members(:two_member) # two@example.com — aucune participation
    @user      = users(:one)
    @wallonie  = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  # ── Helpers de données ──────────────────────────────────────────────────────
  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def create_activity(hub: @wallonie, name: "Formation", academy_status: "confirmed", starts_on: nil, ends_on: nil)
    Project.create!(hub: hub, name: name, kind: "academy", creator: @user,
                    academy_status: academy_status, starts_on: starts_on, ends_on: ends_on)
  end

  # Inscrit un membre (par contact.member_id) OU un email (contact sans member).
  # Réaliste : un membre a UN contact par hub (unicité (hub_id, member_id)) réutilisé
  # pour chaque activité ; on ne crée qu'un Participant par inscription.
  def enroll(activity, member: nil, email: nil, status: "registered")
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact =
      if member
        Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
          c.kind = "person"
          c.first_name = "Part"
          c.last_name = "Icipant"
          c.email = member.email
        end
      else
        Contact.create!(hub: activity.hub, kind: "person", first_name: "Part", last_name: "Icipant", email: email)
      end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: status), title: contact.display_name)
  end

  def assert_body(text)     = assert_match CGI.escapeHTML(text), response.body
  def assert_no_body(text)  = assert_no_match CGI.escapeHTML(text), response.body

  def add_session(activity, title:, starts_at:, ends_at: nil, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, **attrs), title: title)
  end

  # ── Accueil (ISC-263) ───────────────────────────────────────────────────────
  test "the dashboard shows the empty state for a member with no activities" do
    sign_in_portal(@stranger)
    get "/my"
    assert_response :success
    assert_select "[data-testid=accueil-billets-vide]", text: /#{I18n.t("my_semisto.home.waiting.empty_title")}/
    assert_select "[data-testid=accueil-billet]", 0
  end

  # 2026-11-04 : l'accueil vivant donne un billet à chaque rendez-vous à venir
  # ou en cours ; une activité passée n'en a pas.
  test "the dashboard gives a ticket to each upcoming or ongoing activity" do
    enroll(create_activity(name: "Passée", academy_status: "done", starts_on: 40.days.ago.to_date, ends_on: 30.days.ago.to_date), member: @member)
    enroll(create_activity(name: "À venir", starts_on: 20.days.from_now.to_date, ends_on: 22.days.from_now.to_date), member: @member)
    enroll(create_activity(name: "En cours", starts_on: 1.day.ago.to_date, ends_on: 1.day.from_now.to_date), member: @member)

    sign_in_portal
    get "/my"
    assert_response :success
    assert_select "[data-testid=accueil-billet]", 2
    assert_select "[data-testid=accueil-billet]:nth-child(1)", text: /En cours/ do
      assert_select ".mh-countdown", I18n.t("my_semisto.home.tickets.ongoing")
    end
    assert_select "[data-testid=accueil-billet]:nth-child(2)", text: /À venir/ do
      assert_select ".mh-countdown", I18n.t("my_semisto.home.tickets.in_days", count: 20)
    end
    assert_select "[data-testid=accueil-billet]", text: /Passée/, count: 0
    # La strate herbacée compte les activités déjà commencées.
    assert_select "[data-testid=accueil-strate-herbacees]", text: /#{I18n.t("my_semisto.home.strates.herbacees.count", count: 2)}/
  end

  # #995 : une activité annulée à date FUTURE n'a pas de billet, elle n'aura
  # pas lieu. Rétablie, elle retrouve le sien.
  test "une activité annulée à date future n'a pas de billet" do
    enroll(create_activity(name: "À venir", starts_on: 20.days.from_now.to_date, ends_on: 22.days.from_now.to_date), member: @member)
    cancelled = create_activity(name: "Annulée", academy_status: "cancelled",
                              starts_on: 10.days.from_now.to_date, ends_on: 11.days.from_now.to_date)
    enroll(cancelled, member: @member)

    sign_in_portal
    get "/my"
    assert_response :success
    assert_select "[data-testid=accueil-billet]", 1
    assert_select "[data-testid=accueil-billet]", text: /Annulée/, count: 0

    cancelled.update!(academy_status: "confirmed")
    get "/my"
    assert_select "[data-testid=accueil-billet]", 2
    assert_select "[data-testid=accueil-billet]:nth-child(1)", text: /Annulée/
  end

  # ── Liste Academy (ISC-264) ─────────────────────────────────────────────────
  test "the academy list groups activities into the three sections with real statuses" do
    enroll(create_activity(name: "Taille douce", academy_status: "confirmed", starts_on: 1.day.ago.to_date, ends_on: 2.days.from_now.to_date), member: @member)
    enroll(create_activity(name: "Greffe de printemps", academy_status: "planned", starts_on: 15.days.from_now.to_date, ends_on: 16.days.from_now.to_date), member: @member)
    enroll(create_activity(name: "Design 2025", academy_status: "done", starts_on: 60.days.ago.to_date, ends_on: 58.days.ago.to_date), member: @member)
    enroll(create_activity(name: "Chantier annulé", academy_status: "cancelled", starts_on: 5.days.from_now.to_date, ends_on: 6.days.from_now.to_date), member: @member)

    sign_in_portal
    get "/my/academy"
    assert_response :success
    body = response.body

    assert_match I18n.t("my_semisto.academy.sections.ongoing"), body
    assert_match I18n.t("my_semisto.academy.sections.upcoming"), body
    assert_match I18n.t("my_semisto.academy.sections.past"), body

    # Statuts réels rendus (libellés Academio canoniques).
    assert_match I18n.t("academio.status.confirmed"), body # Confirmée
    assert_match I18n.t("academio.status.cancelled"), body # Annulée (activité annulée = visible en Passées)
    assert_select "[data-testid=activity-card]", count: 4
  end

  # Le statut « idea » a été retiré (2026-07-14) : le mot désignait deux choses (un statut
  # d'activité ET le Carnet d'idées). Ce test portait sur les DATES indéfinies, pas sur le
  # statut — « planned » sans dates dit exactement la même chose.
  test "an activity with undefined dates shows the fallback label" do
    enroll(create_activity(name: "Activité sans dates", academy_status: "planned"), member: @member)
    sign_in_portal
    get "/my/academy"
    assert_match I18n.t("my_semisto.academy.dates_undefined"), response.body
  end

  test "the academy list shows the empty state when the member has no activity" do
    sign_in_portal(@stranger)
    get "/my/academy"
    assert_response :success
    assert_match I18n.t("my_semisto.academy.empty_title"), response.body
  end

  test "an unauthenticated visitor is redirected to the portal login" do
    get "/my/academy"
    assert_redirected_to "/my/login"
    get "/my/academy/1"
    assert_redirected_to "/my/login"
  end

  # ── Résolution d'accès member-scopée (ISC-280/283) ──────────────────────────
  test "the member's own activity is reachable (never 404)" do
    activity = create_activity(name: "Mon activité")
    enroll(activity, member: @member)
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=fiche-title]", text: "Mon activité"
  end

  test "an activity the member is NOT enrolled in returns 404" do
    foreign = create_activity(hub: @wallonie, name: "Activité d'un autre")
    enroll(foreign, member: @stranger) # inscrite pour quelqu'un d'autre
    sign_in_portal
    get "/my/academy/#{foreign.id}"
    assert_response :not_found
  end

  test "a cross-hub activity the member is not enrolled in returns 404 (no leak)" do
    other = create_activity(hub: @catalunya, name: "Formation Catalane")
    sign_in_portal
    get "/my/academy/#{other.id}"
    assert_response :not_found
  end

  test "enrollment matched by email alone grants access" do
    activity = create_activity(name: "Inscrite par email")
    enroll(activity, email: @member.email.upcase) # casse différente → LOWER match
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
  end

  test "activities are aggregated across hubs (ISC-280)" do
    wal = create_activity(hub: @wallonie,  name: "Wallonie — taille")
    cat = create_activity(hub: @catalunya, name: "Catalunya — empelt")
    enroll(wal, member: @member)                       # lien par member_id (hub wallonie)
    enroll(cat, member: @member)                       # lien par member_id (hub catalunya)

    sign_in_portal
    get "/my/academy"
    assert_response :success
    assert_match "Wallonie — taille", response.body
    assert_match "Catalunya — empelt", response.body
    # Les deux fiches sont accessibles.
    get "/my/academy/#{wal.id}"
    assert_response :success
    get "/my/academy/#{cat.id}"
    assert_response :success
  end

  # ── Fiche activité (ISC-265) ────────────────────────────────────────────────
  test "the featured session, its topic and practical infos render" do
    activity = create_activity(name: "Formation complète")
    enroll(activity, member: @member)
    add_session(activity, title: "Introduction", starts_at: 3.days.from_now.change(hour: 10), ends_at: 3.days.from_now.change(hour: 16),
                meeting_point: "Parking de la gare", meals_info: "Repas bio partagé",
                accommodation_info: "Gîte sur place", packing_list: "Bottes\nGants\nCarnet")

    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    body = response.body

    assert_select "[data-testid=featured-session]"
    assert_select "[data-testid=featured-eyebrow]", text: I18n.t("my_semisto.academy.featured.eyebrow_upcoming")
    assert_match "Introduction", body
    # Infos pratiques conditionnelles présentes.
    assert_select "[data-testid=practical-infos]"
    assert_match "Parking de la gare", body
    assert_match "Repas bio partagé", body
    assert_match "Gîte sur place", body
    assert_match "Bottes", body
  end

  test "practical infos block is omitted when the session has no logistics" do
    activity = create_activity(name: "Sans logistique")
    enroll(activity, member: @member)
    add_session(activity, title: "Séance nue", starts_at: 2.days.from_now.change(hour: 9))
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=practical-infos]", count: 0
  end

  test "the timeline appears only with more than one session" do
    activity = create_activity(name: "Multi-sessions")
    enroll(activity, member: @member)
    add_session(activity, title: "Séance 1", starts_at: 2.days.from_now.change(hour: 9))
    add_session(activity, title: "Séance 2", starts_at: 9.days.from_now.change(hour: 9))
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_select "[data-testid=sessions-timeline]"
    assert_select "[data-testid=timeline-row]", count: 2
  end

  # ISC-1038 (#1161) — une SÉANCE ANNULÉE au portail. Elle reste dans la frise
  # (le membre l'a notée dans son agenda, la faire disparaître le laisserait
  # sans réponse), avec la pastille « Annulée » ; et elle n'est plus « la
  # prochaine » — la vedette saute à la suivante qui aura vraiment lieu.
  test "une séance annulée porte la pastille « Annulée » et cède la vedette" do
    activity = create_activity(name: "Cursus annulable")
    enroll(activity, member: @member)
    first = add_session(activity, title: "Séance 1", starts_at: 2.days.from_now.change(hour: 9))
    add_session(activity, title: "Séance 2", starts_at: 9.days.from_now.change(hour: 9))
    first.recordable.cancel!(@user)

    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    # Elle reste listée — barrée, avec sa pastille.
    assert_select "[data-testid=timeline-row]", count: 2
    assert_body I18n.t("my_semisto.academy.timeline.state_cancelled")
    # Et la vedette est passée à la séance qui aura lieu.
    assert_body "Séance 2"
  end

  # ── Countdown : paliers FR (voyage temporel) ────────────────────────────────
  test "the featured session countdown renders the right FR tier per horizon" do
    travel_to Time.zone.local(2026, 6, 15, 9, 0) do
      sign_in_portal
      {
        1  => I18n.t("my_semisto.academy.countdown.tomorrow"),
        3  => I18n.t("my_semisto.academy.countdown.days", count: 3),
        10 => I18n.t("my_semisto.academy.countdown.next_week"),
        21 => I18n.t("my_semisto.academy.countdown.weeks", count: 3),
        90 => I18n.t("my_semisto.academy.countdown.months", count: 3)
      }.each do |offset, expected|
        activity = create_activity(name: "Countdown +#{offset}")
        enroll(activity, member: @member)
        add_session(activity, title: "Séance", starts_at: offset.days.from_now.change(hour: 10))
        get "/my/academy/#{activity.id}"
        assert_response :success
        assert_select "[data-testid=featured-countdown]", { text: expected }, "offset #{offset} → #{expected}"
      end
    end
  end

  test "an ongoing featured session shows the in-progress countdown" do
    travel_to Time.zone.local(2026, 6, 15, 12, 0) do
      activity = create_activity(name: "En pleine session")
      enroll(activity, member: @member)
      add_session(activity, title: "Atelier", starts_at: 2.hours.ago, ends_at: 2.hours.from_now)
      sign_in_portal
      get "/my/academy/#{activity.id}"
      assert_response :success
      assert_select "[data-testid=featured-countdown]", text: I18n.t("my_semisto.academy.countdown.ongoing")
      assert_select "[data-testid=featured-eyebrow]", text: I18n.t("my_semisto.academy.featured.eyebrow_ongoing")
    end
  end

  test "a past-only activity features its last session without a countdown" do
    travel_to Time.zone.local(2026, 6, 15, 9, 0) do
      activity = create_activity(name: "Déjà passée", academy_status: "done")
      enroll(activity, member: @member)
      add_session(activity, title: "Dernière séance", starts_at: 10.days.ago.change(hour: 10), ends_at: 10.days.ago.change(hour: 16))
      sign_in_portal
      get "/my/academy/#{activity.id}"
      assert_response :success
      assert_select "[data-testid=featured-eyebrow]", text: I18n.t("my_semisto.academy.featured.eyebrow_past")
      assert_select "[data-testid=featured-countdown]", count: 0
    end
  end

  # ── Album photos de l'activité (retour Michael 2026-07-11) ──────────────────
  test "the fiche shows the activity-level photo album link when present" do
    activity = create_activity(name: "Avec album")
    activity.update!(photo_album_url: "https://photos.app.goo.gl/formation")
    enroll(activity, member: @member)
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "a[data-testid=activity-album][href='https://photos.app.goo.gl/formation'][target=_blank][rel=noopener]",
                  text: /#{I18n.t("my_semisto.academy.activity_album")}/
  end

  # Durcissement : une adresse `javascript:` restée en base ne devient pas un lien.
  test "the fiche omits an activity album whose stored address is not http(s)" do
    activity = create_activity(name: "Album piégé")
    activity.update_columns(photo_album_url: "javascript:alert(document.cookie)")
    enroll(activity, member: @member)
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=activity-album]", count: 0
    assert_select "a[href^='javascript']", count: 0
  end

  test "the fiche omits the activity album link when absent" do
    activity = create_activity(name: "Sans album")
    enroll(activity, member: @member)
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=activity-album]", count: 0
  end

  # ── Badge « Photos » sur les cartes de la liste ──────────────────────────────
  test "the academy list shows a photos badge for an activity-level album" do
    with_album = create_activity(name: "Album formation")
    with_album.update!(photo_album_url: "https://photos.app.goo.gl/formation")
    enroll(with_album, member: @member)
    sign_in_portal
    get "/my/academy"
    assert_response :success
    assert_select "[data-testid=activity-album-badge]", text: /#{I18n.t("my_semisto.academy.album_badge")}/
  end

  test "the academy list shows a photos badge when only a session has an album" do
    activity = create_activity(name: "Album séance")
    enroll(activity, member: @member)
    add_session(activity, title: "Séance photographiée", starts_at: 2.days.from_now.change(hour: 9),
                photo_album_url: "https://photos.app.goo.gl/seance")
    sign_in_portal
    get "/my/academy"
    assert_response :success
    assert_select "[data-testid=activity-album-badge]", count: 1
  end

  test "the academy list omits the photos badge without any album" do
    enroll(create_activity(name: "Sans photos"), member: @member)
    sign_in_portal
    get "/my/academy"
    assert_response :success
    assert_select "[data-testid=activity-album-badge]", count: 0
  end
end
