require "test_helper"

# v2, l'accueil unique (GET /api/v1/home). Ce que ce banc gèle :
# - les cinq blocs, dans l'ordre agir, semaine, projets, hub, toi ;
# - un bloc sans contenu vaut null (l'écran ne le montre pas) ;
# - « ta journée » = en retard + aujourd'hui, jamais plus loin ;
# - la semaine = mes événements des 7 prochains jours, pas ceux d'avant ni d'après ;
# - un projet n'apparaît dans « ce qui a bougé » que si QUELQU'UN D'AUTRE y a agi ;
# - aucune ligne d'un hub dont je ne suis pas membre.
# #378 (the « Bénévole actif » mockup), every new field present with content
# and null without:
# - semaine: video link (notes only with projecto), duration, registered;
# - projets: what moved, by others, at most two items;
# - hub: welcome (directory newcomers only), thanks (to me), playbook (a key
#   page I have not read, projecto only), upcoming (next hub events), admins
#   (replaces the per-hub page);
# - toi: rich Semos (activate | wallet), notebooks, next activity, marketplace;
# - feedback: the recipient I may write to.
# Fictional people only (@exemple.org).
class ApiHomeTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @projet.project_memberships.create!(user: @me)
    @projet.project_memberships.create!(user: @other_one)
    todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @me).root_recording
    @selected_list = Recording.compose!(bucket: @projet, creator: @me, parent: todoset, recordable: Todolist.new, title: "Chantier")
    @agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    sign_in_as @me
  end

  def accueil
    get "/api/v1/home"
    assert_response :success
    JSON.parse(response.body)["home"]
  end

  def tache(title, due_on: nil)
    r = Recording.compose!(bucket: @projet, creator: @me, parent: @selected_list, recordable: Todo.new(due_on: due_on), title: title)
    r.recordable.assignees << @me
    r
  end

  def evenement(title, starts_at:, location: "Les 4 Sources", participant: true, duree: 1.hour)
    entry = ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + duree, location: location)
    Recording.compose!(bucket: @projet, creator: @me, parent: @agenda, title: title, recordable: entry)
    entry.schedule_entry_participants.create!(user: @me) if participant
    entry
  end

  def token_without_projecto
    ApiToken.create!(user: @me, hub: @hub, name: "test sans projecto", scopes: [ "academio" ]).raw_token
  end

  def home_by_token(token)
    delete session_path
    get "/api/v1/home", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :success
    JSON.parse(response.body)["home"]
  end

  def news!(title)
    hq = @hub.ensure_hq!(@me)
    board = (hq.tools.find_by(kind: "message_board") || hq.install_tool!(kind: "message_board", name: "Fil", creator: @me)).root_recording
    category = MessageCategory.find_by(bucket: hq, name: "Nouvelles du mois") || MessageCategory.append(hq, { name: "Nouvelles du mois" }, by: MessageCategory::SYSTEME)
    recording = Recording.compose!(bucket: hq, creator: @me, parent: board, recordable: Message.new(body: "<p>Des nouvelles.</p>"), title: title)
    recording.recordable.categorize!(category)
    recording
  end

  def thank!
    mission = Mission.create!(hub: @hub, title: "Accueillir les nouveaux", places: 2, status: "open")
    MissionThank.create!(mission: mission, from_member: @other_one.member, to_member: @me.member, note: "Merci pour samedi.")
  end

  def activity!
    activity = Project.create!(hub: @hub, name: "Greffe en fente", kind: "academy", academy_status: "confirmed", creator: @me)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
    calendar = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
    Recording.compose!(bucket: activity, creator: @me, parent: calendar, title: "Séance",
                       recordable: ScheduleEntry.new(starts_at: 10.days.from_now, ends_at: 10.days.from_now + 3.hours))
    contact = @hub.contacts.create!(kind: "person", first_name: "Une", email: "une.benevole@exemple.org", member: @me.member)
    Recording.compose!(bucket: activity, creator: @me, parent: list, recordable: Participant.new(contact: contact, status: "registered", source: "form"))
    activity
  end

  def wallet!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.current - 30))
    Semos::Wallet.activate!(@me.member, accepted_version: SemosCharter::VERSION)
  end

  def open_semos!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.current - 30))
  end

  def carnet!(title, hub: @hub, publish: true)
    notebook = hub.carnets.new(created_by: @me)
    assert notebook.apply({ title: title, description: "<p>Pas à pas.</p>" }, pdf: fixture_file_upload("document.pdf", "application/pdf"),
                        author_ids: [ @other_one.member.id ], publish: publish)
    notebook
  end

  def listing!(member, hub, at)
    MarketplaceListing.create!(hub: hub, member: member, kind: "product", title: "Greffons", price_semos: "1", stock: 5,
                               location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true).tap { _1.update_columns(published_at: at) }
  end

  def newcomer!(name, hub: @hub, visible: true)
    m = Member.create!(name: name, email: "#{name.parameterize}@exemple.org", visible_in_directory: visible)
    MemberEnrollment.create!(member: m, hub: hub, status: "active", joined_on: Date.current - 3)
    m
  end

  test "les cinq blocs, dans l'ordre, et les hubs de la personne" do
    body = accueil
    assert_equal %w[date hubs invitation_annuaire vers_designs agir semaine projets hub toi feedback], body.keys
    assert_includes body["hubs"].map { _1["id"] }, @hub.id
  end

  test "ta journée : en retard et aujourd'hui, pas demain" do
    tache("Commander les greffons", due_on: Date.current - 2)
    tache("Tailler les pommiers", due_on: Date.current)
    tache("Préparer l'AG", due_on: Date.current + 3)
    tache("Sans échéance")

    act = accueil["agir"]
    assert_equal [ "Commander les greffons", "Tailler les pommiers" ], act["taches_du_jour"].map { _1["title"] }
    assert_equal 1, act["taches_en_retard"]
    assert act["taches_ouvertes"] >= 4
    assert_equal @hub.id, act["taches_du_jour"].first["hub_id"]
  end

  test "ta journée : puis mes tâches « à suivre », cinq au plus, le reste compté" do
    tache("En retard", due_on: Date.current - 1)
    to_follow = tache("Choisie à la main")
    UpNextItem.toggle!(user: @me, recording: to_follow)
    6.times { |i| tache("Plus tard #{i}", due_on: Date.current + 5) }

    act = accueil["agir"]
    assert_equal [ "En retard", "Choisie à la main" ], act["taches_du_jour"].map { _1["title"] }
    assert act["taches_du_jour"].last["prioritaire"]
    assert_equal act["taches_ouvertes"] - 2, act["autres_taches"]

    7.times { |i| tache("Urgente #{i}", due_on: Date.current) }
    act = accueil["agir"]
    assert_equal 5, act["taches_du_jour"].size, "jamais la liste entière"
  end

  test "la semaine : mes événements des 7 prochains jours seulement" do
    evenement("Hier", starts_at: 1.day.ago)
    evenement("Chantier participatif", starts_at: 2.days.from_now)
    evenement("Dans trois semaines", starts_at: 21.days.from_now)

    titles = accueil["semaine"].map { _1["title"] }
    assert_equal [ "Chantier participatif" ], titles
  end

  test "projets : seulement ce que d'autres ont fait bouger" do
    projects = accueil["projets"]
    assert_empty projects["a_bouge"].select { _1["id"] == @projet.id }, "mes propres gestes ne comptent pas"

    water = Recording.compose!(bucket: @projet, creator: @other_one, parent: @selected_list, recordable: Todo.new, title: "Arroser")
    water.record_event!(actor: @other_one, action: "created")
    projects = accueil["projets"]
    row = projects["a_bouge"].find { _1["id"] == @projet.id }
    assert row, "le projet où un autre a agi apparaît"
    assert row["evenements"].positive?
  end

  test "aucune ligne d'un hub dont je ne suis pas membre" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    # Le décor d'un hub étranger se pose au nom de son admin, pas du mien.
    Current.set(user: @other_one, hub: elsewhere) do
      project = Project.create!(hub: elsewhere, name: "Ailleurs", kind: "circle", creator: @other_one)
      project.project_memberships.create!(user: @other_one)
      todoset = project.install_tool!(kind: "todoset", name: "À faire", creator: @other_one).root_recording
      list = Recording.compose!(bucket: project, creator: @other_one, parent: todoset, recordable: Todolist.new, title: "L")
      r = Recording.compose!(bucket: project, creator: @other_one, parent: list, recordable: Todo.new(due_on: Date.current), title: "Pas pour moi")
      r.recordable.assignees << @me
    end

    body = accueil
    assert_not_includes body["hubs"].map { _1["id"] }, elsewhere.id
    titles = Array(body.dig("agir", "taches_du_jour")).map { _1["title"] }
    assert_not_includes titles, "Pas pour moi"
  end

  test "une mention dans un salon n'est pas comptée deux fois (déjà dans les messages)" do
    channel = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    task = tache("Greffer", due_on: Date.current)
    Notification.create!(recipient: @me, actor: @other_one, recording: channel, kind: "mention", hub: @hub)
    Notification.create!(recipient: @me, actor: @other_one, recording: task, kind: "mention", hub: @hub)

    act = accueil["agir"]
    assert_equal 1, act["mentions_non_lues"]
    assert_equal [ task.id ], act["mentions"].map { _1["recording_id"] }
  end

  test "waiting : a mention, a task and an event entrusted by someone else, each once" do
    read = tache("Mention lue")
    mention = tache("Compte rendu")
    entrusted = tache("Choisir les photos")
    done = tache("Déjà faite").tap { _1.recordable.update!(completed: true) }
    former = tache("Confiée il y a un mois")
    entry = evenement("Visite d'un terrain", starts_at: 2.days.from_now)
    notifier = ->(recording, kind, **attrs) { Notification.create!({ recipient: @me, actor: @other_one, recording: recording, kind: kind, hub: @hub }.merge(attrs)) }
    notifier.(read, "mention", read_at: Time.current)
    notifier.(done, "assignment")
    notifier.(former, "assignment", created_at: 30.days.ago)
    notifier.(tache("Par moi"), "assignment", actor: @me)
    2.times { |i| notifier.(mention, "mention", created_at: (3 + i).hours.ago) }
    notifier.(entrusted, "assignment", created_at: 2.hours.ago)
    notifier.(entry.recording, "assignment", created_at: 1.hour.ago)

    act = accueil["agir"]
    assert_equal [ %w[event Visite\ d'un\ terrain], %w[task Choisir\ les\ photos], %w[mention Compte\ rendu] ], act["waiting"].map { _1.values_at("kind", "title") }
    assert_equal [ @other_one.display_name ], act["waiting"].map { _1["actor_short"] }.uniq
    assert_equal 0, act["waiting_others"]

    notifier.(tache("Encore une"), "mention")
    act = accueil["agir"]
    assert_equal 3, act["waiting"].size
    assert_equal 1, act["waiting_others"]
  end

  test "waiting : a task already shown today, or trashed, is not asked twice" do
    of_the_day = tache("Tailler", due_on: Date.current)
    discarded = tache("Jetée")
    [ of_the_day, discarded ].each { |r| Notification.create!(recipient: @me, actor: @other_one, recording: r, kind: "assignment", hub: @hub) }
    discarded.update_columns(status: "trashed")
    assert_empty accueil["agir"]["waiting"]
  end

  test "semaine : who else is there, without me, and whether an agenda is ready" do
    entry = evenement("Weekly", starts_at: 1.day.from_now)
    entry.schedule_entry_participants.create!(user: @other_one)
    row = accueil["semaine"].first
    assert_equal [ @other_one.display_name ], row["people"]
    assert_equal 0, row["people_others"]
    refute row["has_agenda"]
    refute row["ended"]

    entry.agenda_items.create!(title: "Places du printemps", position: 0)
    assert accueil["semaine"].first["has_agenda"]
  end

  test "un événement annulé reste dans la semaine, marqué annulé" do
    entry = evenement("Taille annulée", starts_at: 2.days.from_now)
    entry.update_columns(cancelled_at: Time.current)
    row = accueil["semaine"].find { _1["title"] == "Taille annulée" }
    assert row["cancelled"]
  end

  test "un bloc sans contenu vaut null" do
    body = accueil
    assert_nil body["semaine"], "aucun événement : pas de bloc semaine"
  end

  test "semaine : the video link, the duration and « registered »" do
    entry = evenement("Les midis de Semisto", starts_at: 2.days.from_now, location: "https://meet.google.com/abc-defg-hij", duree: 45.minutes)
    row = accueil["semaine"].find { _1["title"] == "Les midis de Semisto" }
    assert_equal "https://meet.google.com/abc-defg-hij", row["video_url"]
    assert_equal 45, row["duration_minutes"]
    refute row["registered"], "a participant is not « registered » through a form"

    entry.update_columns(cancelled_at: Time.current)
    assert_nil accueil["semaine"].find { _1["title"] == "Les midis de Semisto" }["video_url"], "a cancelled meeting cannot be joined"
  end

  test "semaine : an event I registered to through its form, without being a participant" do
    entry = evenement("Chantier participatif", starts_at: 3.days.from_now, participant: false)
    assert_nil accueil["semaine"], "neither participant nor registered: not mine"

    form = entry.create_registration_form!(enabled: true)
    form.registrations.create!(first_name: "Une", last_name: "Bénévole", email: @me.email_address.upcase)
    row = accueil["semaine"].find { _1["title"] == "Chantier participatif" }
    assert row["registered"]

    form.registrations.update_all(cancelled_at: Time.current)
    assert_nil accueil["semaine"], "a cancelled registration no longer counts"
  end

  test "semaine : the link written in the notes needs projecto" do
    entry = evenement("Visio des bénévoles", starts_at: 2.days.from_now, location: "En ligne")
    entry.update!(notes: "<p>Lien : https://meet.google.com/xyz-abcd-efg</p>")
    assert_equal "https://meet.google.com/xyz-abcd-efg", accueil["semaine"].first["video_url"]

    assert_nil home_by_token(token_without_projecto)["semaine"].first["video_url"]
  end

  test "projets : what moved, by others, two items at most" do
    table = @projet.install_tool!(kind: "message_board", name: "Messages", creator: @me).root_recording
    vault = @projet.install_tool!(kind: "vault", name: "Documents", creator: @me).root_recording
    2.times { |i| Recording.compose!(bucket: @projet, creator: @other_one, parent: table, recordable: Message.new(body: "<p>Salut</p>"), title: "Message #{i}").record_event!(actor: @other_one, action: "created") }
    Recording.compose!(bucket: @projet, creator: @me, parent: table, recordable: Message.new(body: "<p>Moi</p>"), title: "Le mien").record_event!(actor: @me, action: "created")
    doc = Recording.compose!(bucket: @projet, creator: @me, parent: vault, recordable: Document.new(body: "<p>v1</p>"), title: "Plan de plantation")
    doc.record_event!(actor: @other_one, action: "updated")

    row = accueil["projets"]["a_bouge"].find { _1["id"] == @projet.id }
    assert_equal [ { "kind" => "messages", "count" => 2 }, { "kind" => "documents", "count" => 1, "by" => @other_one.display_name } ], row["detail"]

    Recording.compose!(bucket: @projet, creator: @other_one, parent: @selected_list, recordable: Todo.new, title: "Pailler")
    row = accueil["projets"]["a_bouge"].find { _1["id"] == @projet.id }
    assert_equal [ "messages", "todos" ], row["detail"].map { _1["kind"] }, "two items at most, messages first"
  end

  test "hub : welcome shows the directory's newcomers, never a hidden one" do
    newcomer!("Ondine Fictive")
    newcomer!("Discrète Fictive", visible: false)
    welcome = accueil["hub"]["welcome"]
    assert_equal [ "Ondine Fictive" ], welcome.map { _1["name"] }
    assert_equal "Membre", welcome.first["role"]
    assert_equal @hub.id, welcome.first["hub_id"]
    assert welcome.first.key?("commune")
  end

  test "hub : welcome stays empty from another hub" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    newcomer!("Lointaine Fictive", hub: elsewhere)
    assert_nil accueil.dig("hub", "welcome"), "another hub's newcomers stay out"
  end

  test "hub : the latest thank addressed to me, with its note" do
    mission = Mission.create!(hub: @hub, title: "Accueillir les nouveaux", places: 2, status: "open")
    MissionThank.create!(mission: mission, from_member: @other_one.member, to_member: @me.member, note: "Merci pour l'accueil de samedi.")
    MissionThank.create!(mission: mission, from_member: @me.member, to_member: @other_one.member, note: "Pas pour moi.")
    thanks = accueil["hub"]["thanks"]
    assert_equal "Merci pour l'accueil de samedi.", thanks["note"]
    assert_equal @other_one.member.first_name, thanks["from"]
    assert_equal mission.id, thanks["mission_id"]

    travel 15.days
    assert_nil accueil.dig("hub", "thanks"), "an old thank is no longer shown"
  end

  test "hub : a key Playbook page I have not read, projecto only" do
    @hub.ensure_hq!(@me)
    chapter = PlaybookChapter.compose!(hub: @hub, creator: @me, title: "Accueil")
    page = PlaybookPage.compose!(chapter, creator: @me, title: "Accueillir un nouveau bénévole",
                                           body: "<p>Le guide.</p>", status: "published", key_page: true)
    playbook = accueil["hub"]["playbook"]
    assert_equal({ "recording_id" => page.id, "title" => "Accueillir un nouveau bénévole", "hub_id" => @hub.id }, playbook)

    assert_nil home_by_token(token_without_projecto)["hub"], "a token without projecto does not read the Playbook"

    sign_in_as @me
    PlaybookRead.create!(user: @me, playbook_page: page.recordable)
    assert_nil accueil.dig("hub", "playbook"), "read: no longer to read"
  end

  test "hub : upcoming events of my hubs, soonest first, with hub_id" do
    evenement("Taille des fruitiers", starts_at: 2.days.from_now)
    evenement("Plus tard", starts_at: 10.days.from_now)
    evenement("Passé", starts_at: 2.days.ago)
    upcoming = accueil["hub"]["upcoming"]
    assert_equal [ "Taille des fruitiers", "Plus tard" ], upcoming.map { _1["title"] }
    assert_equal @hub.id, upcoming.first["hub_id"]
    assert upcoming.first.key?("openable")
  end

  test "hub : admins of each of my hubs, human accounts only" do
    @other_one.memberships.find_by!(hub: @hub).update!(role: "admin")
    robot = User.create!(email_address: "robot-home-admins@exemple.org", full_name: "Robot", kind: "ai", password: SecureRandom.hex(16))
    Membership.create!(user: robot, hub: @hub, role: "admin")
    wallonie = accueil["hub"]["admins"].find { _1["hub_id"] == @hub.id }
    assert_equal @hub.name, wallonie["name"]
    assert_equal [ @me.id, @other_one.id ].sort, wallonie["people"].map { _1["id"] }.sort
    assert_equal({ @me.id => true, @other_one.id => false }, wallonie["people"].to_h { [ _1["id"], _1["me"] ] })
  end

  test "toi : my next activity as a participant" do
    activity = activity!
    following = accueil["toi"]["next_activity"]
    assert_equal({ "id" => activity.id, "name" => "Greffe en fente", "day" => 10.days.from_now.to_date.iso8601 }, following)
  end

  test "toi : the next activity's day is the Brussels day, even late in the evening" do
    travel_to Time.utc(2026, 12, 15, 23, 30) do
      activity = activity!
      following = accueil["toi"]["next_activity"]
      assert_equal "2026-12-26", following["day"], "seance at 00:30 Brussels on the 26th (#{activity.id})"
    end
  end

  test "toi : no next activity without a registration" do
    activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", academy_status: "confirmed", creator: @me)
    calendar = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
    Recording.compose!(bucket: activity, creator: @me, parent: calendar, title: "Séance",
                       recordable: ScheduleEntry.new(starts_at: 10.days.from_now, ends_at: 10.days.from_now + 3.hours))
    assert_nil accueil.dig("toi", "next_activity")
  end

  test "toi : new marketplace listings of my hubs, by others, this week" do
    listing!(@other_one.member, @hub, 2.days.ago)
    listing!(@other_one.member, @hub, 20.days.ago)
    listing!(@me.member, @hub, 1.day.ago)
    assert_equal 1, accueil["toi"]["marketplace_new"]
  end

  test "toi : the marketplace stays closed to a member outside the ASBL" do
    listing!(@other_one.member, @hub, 2.days.ago)
    @me.member.member_enrollments.destroy_all
    assert_nil accueil.dig("toi", "marketplace_new")
  end

  test "toi : the marketplace never counts another hub's listings" do
    elsewhere = Hub.create!(name: "Semisto Ailleurs", slug: "ailleurs-marketplace", currency: "EUR")
    seller = Member.create!(name: "Basile Fictif", email: "basile.fictif@exemple.org")
    listing = MarketplaceListing.new(hub: elsewhere, member: seller, kind: "product", title: "Greffons", price_semos: "1", stock: 5,
                                     location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true)
    listing.save!(validate: false) # the seller's own hub, not one of mine: the decor skips the enrollment
    listing.update_columns(published_at: 1.day.ago, status: "published")
    assert_nil accueil.dig("toi", "marketplace_new")
  end

  test "invitation_annuaire : true when the directory invite is open, else null" do
    @me.member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    assert_equal true, accueil["invitation_annuaire"]

    @me.member.update!(visible_in_directory: true)
    assert_nil accueil["invitation_annuaire"]
  end

  test "toi : herbarium teaser when I have lived activities with stamps" do
    assert_nil accueil.dig("toi", "herbarium")
    day = Date.current - 30
    activity = Project.create!(hub: @hub, name: "Taille d'hiver", kind: "academy", academy_status: "confirmed", creator: @me)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Une", email: "une.benevole@exemple.org", member: @me.member)
    Recording.compose!(bucket: activity, creator: @me, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered", source: "form"), title: @me.member.name)
    calendar = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
    Recording.compose!(bucket: activity, creator: @me, parent: calendar, title: "Séance",
                       recordable: ScheduleEntry.new(starts_at: day.in_time_zone.change(hour: 9),
                                                     ends_at: day.in_time_zone.change(hour: 17), location: "Yvoir"))
    assert_equal({ "lived" => 1 }, accueil.dig("toi", "herbarium"))
    assert_nil home_by_token(token_without_projecto).dig("toi", "herbarium")
  end

  test "toi : Mes Semos as a wallet when the charter is accepted" do
    wallet!
    semos = accueil.dig("toi", "semos")
    assert_equal "wallet", semos["state"]
    assert_kind_of Integer, semos["balance_cents"]
    assert_kind_of Integer, semos["month_gain_cents"]
  end

  test "toi : Mes Semos invites to activate when Semos are open without a wallet" do
    open_semos!
    assert_equal({ "state" => "activate" }, accueil.dig("toi", "semos"))
  end

  test "toi : Nouveaux Carnets, two at most, none outside the association" do
    carnet!("La greffe pas à pas")
    travel 1.day
    ponds = carnet!("Creuser une mare")
    travel 1.day
    hedge = carnet!("Une haie nourricière")
    carnet!("Un brouillon", publish: false)

    notebooks = accueil.dig("toi", "notebooks")
    assert_equal [ hedge.id, ponds.id ], notebooks.map { _1["id"] }
    assert_equal "/app/member/notebooks/#{hedge.id}", notebooks.first["url"]

    @me.member.member_enrollments.destroy_all
    assert_nil accueil.dig("toi", "notebooks")
  end

  # Each member-space block borrows its source screen's gate (projecto in the
  # hub): the session reads it, a token without projecto never does.
  {
    "news"            => [ -> { news!("Nouvelles de décembre") }, %w[hub news] ],
    "welcome"         => [ -> { newcomer!("Ondine Fictive") }, %w[hub welcome] ],
    "thanks"          => [ -> { thank! }, %w[hub thanks] ],
    "upcoming"        => [ -> { evenement("Bientôt", starts_at: 2.days.from_now) }, %w[hub upcoming] ],
    "admins"          => [ -> { Membership.find_by!(user: @other_one, hub: @hub).update!(role: "admin") }, %w[hub admins] ],
    "next_activity"   => [ -> { activity! }, %w[toi next_activity] ],
    "marketplace_new" => [ -> { listing!(@other_one.member, @hub, 2.days.ago) }, %w[toi marketplace_new] ],
    "semos"           => [ -> { wallet! }, %w[toi semos] ],
    "notebooks"       => [ -> { carnet!("Une haie nourricière") }, %w[toi notebooks] ],
    "herbarium"       => [ -> {
      day = Date.current - 30
      activity = Project.create!(hub: @hub, name: "Taille d'hiver", kind: "academy", academy_status: "confirmed", creator: @me)
      list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
      contact = @hub.contacts.create!(kind: "person", first_name: "Une", email: "une.herbier@exemple.org", member: @me.member)
      Recording.compose!(bucket: activity, creator: @me, parent: list,
                         recordable: Participant.new(contact: contact, status: "registered", source: "form"), title: @me.member.name)
      calendar = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
      Recording.compose!(bucket: activity, creator: @me, parent: calendar, title: "Séance",
                         recordable: ScheduleEntry.new(starts_at: day.in_time_zone.change(hour: 9),
                                                       ends_at: day.in_time_zone.change(hour: 17), location: "Yvoir"))
    }, %w[toi herbarium] ]
  }.each do |block, (setup, path)|
    test "#{block} needs projecto: a token without it never reads it" do
      instance_exec(&setup)
      assert_not_nil accueil.dig(*path), "the session reads #{block}"
      assert_nil home_by_token(token_without_projecto).dig(*path)
    end
  end

  test "feedback : the recipient I may write to, never myself" do
    assert_nil accueil["feedback"]
    recipient = User.create!(email_address: User::FEEDBACK_RECIPIENT_EMAIL, full_name: "Hector Fictif", password: "secret-pass-123")
    @hub.memberships.create!(user: recipient, role: "admin")
    assert_equal({ "user_id" => recipient.id, "hub_id" => @hub.id }, accueil["feedback"])

    sign_in_as recipient
    assert_nil accueil["feedback"]
  end

  test "sans session, l'accueil est refusé" do
    delete session_path
    get "/api/v1/home"
    assert_response :unauthorized
  end
end
