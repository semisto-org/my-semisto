require "test_helper"

class ScheduleIcalWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 7, 1, 14), ends_at: Time.utc(2026, 7, 1, 16), location: "Les 4 Sources"),
                       title: "Chantier participatif")
  end

  test "the schedule exports a valid iCal feed" do
    get ical_schedule_path(@schedule)
    assert_response :success
    assert_equal "text/calendar", response.media_type
    assert_match "BEGIN:VCALENDAR", response.body
    assert_match "SUMMARY:Chantier participatif", response.body
    assert_match "DTSTART:20260701T140000Z", response.body
    assert_match "LOCATION:Les 4 Sources", response.body
    assert_match "END:VCALENDAR", response.body
  end

  # ── « Ajouter à mon agenda… » (relevé sur la fiche d'événement de Basecamp) ──

  test "un événement s'exporte seul, en pièce jointe" do
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 8, 3, 9),
                                                           ends_at: Time.utc(2026, 8, 6, 17),
                                                           location: "Yvoir, Belgique"),
                             title: "Chantier de plantation")

    get ical_schedule_entry_path(rec)

    assert_response :success
    assert_equal "text/calendar", response.media_type
    assert_match(/attachment/, response.headers["Content-Disposition"],
      "c'est un téléchargement : on emporte la rencontre, on ne s'abonne pas au projet")
    assert_match(/filename[^;]*chantier-de-plantation\.ics/, response.headers["Content-Disposition"])

    assert_equal 1, response.body.scan("BEGIN:VEVENT").size, "un seul événement, pas le calendrier"
    assert_match "SUMMARY:Chantier de plantation", response.body
    assert_match "DTSTART:20260803T090000Z", response.body
    assert_match "DTEND:20260806T170000Z", response.body
    # La virgule d'un lieu est un séparateur en RFC 5545 : non échappée, elle
    # coupe la ligne en deux champs et le lieu arrive tronqué dans l'agenda.
    assert_match "LOCATION:Yvoir\\, Belgique", response.body
  end

  test "l'export d'une série emporte sa règle de répétition" do
    entry = ScheduleEntry.new(starts_at: Time.utc(2026, 8, 3, 9), recurrence: "weekly",
                              recurrence_role: "series")
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Réunion hebdo")

    get ical_schedule_entry_path(rec)

    assert_match "RRULE:FREQ=WEEKLY", response.body,
      "sans RRULE, l'agenda du téléphone ne montre qu'une occurrence"
  end

  # ── ISC-1044 (#1161) — UN ÉVÉNEMENT ANNULÉ, DANS LES TROIS SORTIES ──────────
  #
  # Trois sorties, une seule règle : le flux du projet, le flux du hub et
  # « Ajouter à mon agenda… ». Ce que l'agenda abonné doit lire — `STATUS`, le
  # préfixe, l'absence d'alarme — et surtout l'UID INCHANGÉ : c'est lui qui fait
  # que l'événement se met à jour au lieu d'apparaître une seconde fois à côté
  # de l'original.
  test "un événement annulé : STATUS, préfixe, aucune VALARM, et le MÊME UID" do
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: 3.days.from_now),
                             title: "Semisto Day — automne")

    get ical_schedule_entry_path(rec)
    before = response.body
    assert_match "BEGIN:VALARM", before
    uid = before[/^UID:.*$/]

    rec.recordable.cancel!(@user)

    get ical_schedule_entry_path(rec)
    after = response.body
    assert_match "STATUS:CANCELLED", after
    assert_match "SUMMARY:Annulé : Semisto Day — automne", after
    assert_no_match(/BEGIN:VALARM/, after)
    assert_equal uid, after[/^UID:.*$/], "l'UID doit rester le même, sinon l'agenda crée un doublon"

    # Rétabli → lignes normales.
    rec.recordable.reinstate!(@user)
    get ical_schedule_entry_path(rec)
    assert_no_match(/STATUS:CANCELLED/, response.body)
    assert_match "BEGIN:VALARM", response.body
  end

  test "le flux du PROJET dit l'annulation" do
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 7, 2, 14)),
                             title: "Atelier taille")
    rec.recordable.cancel!(@user)

    get ical_schedule_path(@schedule)
    assert_response :success
    assert_match "STATUS:CANCELLED", response.body
    assert_match "SUMMARY:Annulé : Atelier taille", response.body
  end

  test "le flux du HUB dit l'annulation lui aussi" do
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: 5.days.from_now),
                             title: "Comité d'accueil")
    rec.recordable.cancel!(@user)

    get calendar_feed_path(token: @user.signed_id(purpose: :calendar_feed), hub_id: @hub.id)
    assert_response :success
    assert_match "STATUS:CANCELLED", response.body
    assert_match "SUMMARY:Annulé : Comité d'accueil", response.body
  end

  # L'export passe par `visible_recordings` comme le reste de l'écran : il hérite
  # donc de l'isolation entre hubs sans la réécrire. Le prouver ici, c'est vérifier
  # qu'on n'a pas ouvert une porte latérale en ajoutant la route.
  test "l'export d'un événement d'un autre hub est introuvable" do
    elsewhere = Hub.create!(name: "Autre hub", slug: "autre-hub-ical")
    other = Project.create!(hub: elsewhere, name: "Projet d'ailleurs", kind: "circle", creator: @user)
    # #1170 — la garde d'écriture lit `Current.user` : le décor se pose au nom de
    # quelqu'un qui a le droit d'écrire dans ce projet. Ajouter le créateur aux
    # membres est d'ailleurs l'état que l'application produit toujours.
    other.project_memberships.find_or_create_by!(user: @user)
    sched = other.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    rec = Recording.compose!(bucket: other, creator: @user, parent: sched,
                             recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 8, 3, 9)),
                             title: "Secret")

    get ical_schedule_entry_path(rec)
    assert_response :not_found
  end
end
