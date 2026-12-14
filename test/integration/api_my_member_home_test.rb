require "test_helper"

# v2, #377: the member space home (GET /api/v1/my/member_home), the « Membre »
# profile of the single home. What this bench freezes:
# - the header: first name, today, « membre depuis » (earliest enrollment);
# - the hub card: the latest « Nouvelles du mois » of MY hubs only, its hub,
#   author, date and lead; null without one;
# - Academy: my next activity where I am REGISTERED (never a trainer access,
#   never a cancelled registration), its dates, place, carpooling (not once
#   done) and documents;
# - My Semos: null while closed, « activate » without a wallet; balance,
#   this month's gain and its reason;
# - New notebooks: two at most, the latest first, never a draft nor another
#   hub's, and none for someone who is not an association member;
# - the herbarium: null when empty; lived activities and their stamps;
# - the thank-yous of the week (« toi » when they are for me), the directory
#   invitation and its two gestures (same origin required);
# - only MY member record; without one 404; without a session 401.
# Fictional people.
class ApiMyMemberHomeTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 11, 4, 9, 0)
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    sign_in_as @user
  end

  teardown { travel_back }

  def lire
    get "/api/v1/my/member_home"
    assert_response :success
    JSON.parse(response.body)["member_home"]
  end

  def newcomer(name, city:, joined: 3.days.ago.to_date, visible: true)
    m = Member.create!(name: name, email: "#{name.parameterize}@exemple.org", city: city, visible_in_directory: visible)
    MemberEnrollment.create!(member: m, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: joined)
    m
  end

  def contact_of(member, hub: @hub)
    Contact.find_or_create_by!(hub: hub, member: member) do |c|
      c.kind = "person"
      c.first_name = member.name
      c.last_name = "Membre"
      c.email = member.email
    end
  end

  def activity_with_session(name, day, status: "registered", register: true, location: "Yvoir")
    activity = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, academy_status: "confirmed")
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    if register
      Recording.compose!(bucket: activity, creator: @user, parent: list,
                         recordable: Participant.new(contact: contact_of(@member), status: status), title: @member.name)
    end
    schedule = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule, title: "Séance",
                       recordable: ScheduleEntry.new(starts_at: day.in_time_zone.change(hour: 9),
                                                     ends_at: day.in_time_zone.change(hour: 17), location: location))
    activity
  end

  def add_document(activity, name)
    doc = TrainingDocument.new(name: name, uploaded_by: "team", uploaded_at: Time.current)
    doc.file.attach(io: StringIO.new("%PDF-1.4 demo"), filename: name, content_type: "application/pdf")
    Recording.compose!(bucket: activity, creator: @user, recordable: doc, title: name)
  end

  def nouvelle(titre, corps, hub: @hub)
    qg = hub.ensure_hq!(@user)
    board = (qg.tools.find_by(kind: "message_board") || qg.install_tool!(kind: "message_board", name: "Fil", creator: @user)).root_recording
    cat = MessageCategory.find_by(bucket: qg, name: "Nouvelles du mois") || MessageCategory.append(qg, { name: "Nouvelles du mois" }, by: MessageCategory::SYSTEME)
    rec = Recording.compose!(bucket: qg, creator: @user, parent: board, recordable: Message.new(body: corps), title: titre)
    rec.recordable.categorize!(cat)
    rec
  end

  def carnet!(title, hub: @hub, publish: true)
    carnet = hub.carnets.new(created_by: @user)
    assert carnet.apply({ title: title, description: "<p>Pas à pas.</p>" }, pdf: fixture_file_upload("document.pdf", "application/pdf"),
                        author_ids: [ members(:two_member).id ], publish: publish)
    carnet
  end

  test "the header: first name, today, member since the earliest enrollment" do
    member_enrollments(:one_wallonie).update!(joined_on: Date.new(2019, 3, 12))
    d = lire
    assert_equal "One", d["first_name"]
    assert_equal "2026-11-04", d["today"]
    assert_equal "2019-03-12", d["member_since"]
    assert_equal %w[first_name today member_since invitation_annuaire vers_designs news activity semos notebooks herbarium mercis].sort, d.keys.sort,
                 "the home says nothing the screen does not show (no scene, poll, quest, jar or newcomers)"
  end

  test "everything empty: each block is null or empty, never an empty card" do
    d = lire
    assert_nil d["news"]
    assert_nil d["activity"]
    assert_nil d["semos"]
    assert_equal [], d["notebooks"]
    assert_nil d["herbarium"]
    assert_equal [], d["mercis"]
  end

  test "the hub card: the latest news of my hubs, its hub, author, lead and page; never another hub's" do
    nouvelle("Septembre au verger", "<p>La récolte des noix.</p>")
    travel 1.hour
    derniere = nouvelle("Octobre en forêt comestible", "<p>#{"Les plantations commencent au verger. " * 20}</p>")
    ailleurs = Hub.create!(name: "Semisto Ailleurs", slug: "ailleurs-member-home", currency: "EUR")
    travel 1.hour
    nouvelle("Nouvelles d'un autre hub", "<p>Ailleurs.</p>", hub: ailleurs)

    news = lire["news"]
    assert_equal derniere.id, news["id"]
    assert_equal @hub.name, news["hub"]
    assert_equal "Octobre en forêt comestible", news["title"]
    assert_equal @user.display_name, news["author"]
    assert_equal derniere.created_at.iso8601, news["published_at"]
    assert news["lead"].start_with?("Les plantations commencent au verger.")
    assert news["lead"].length <= AccueilMembre::LEAD_LENGTH
    assert news["lead"].end_with?("…")
    assert_equal "/app/news/#{derniere.id}", news["url"]
  end

  test "Academy: my next registered activity, its dates, place, carpooling and documents" do
    plus_tard = activity_with_session("Taille d'hiver", Date.current + 20)
    prochaine = activity_with_session("Welcome Day", Date.current + 4, location: "Les 4 Sources")
    add_document(prochaine, "Programme.pdf")
    add_document(prochaine, "Plan d'accès.pdf")

    activite = lire["activity"]
    assert_equal prochaine.id, activite["id"]
    assert_equal "Welcome Day", activite["name"]
    jour = Date.current + 4
    assert_equal ApplicationController.helpers.extend(MySemistoHelper).my_semisto_date_range(jour, jour), activite["dates"]
    assert_equal "Les 4 Sources", activite["place"]
    assert activite["carpooling"]
    assert_equal 2, activite["documents"]
    assert_equal "/app/member/activities/#{prochaine.id}", activite["url"]
    assert_not_equal plus_tard.id, activite["id"]

    # The activity screen's rule: no carpooling once the activity is done (#995), even before its last day.
    prochaine.update!(academy_status: "done")
    activite = lire["activity"]
    assert_equal prochaine.id, activite["id"]
    assert_not activite["carpooling"]
  end

  test "Academy: never a trainer access, a cancelled registration nor a past activity" do
    activity_with_session("Passée", Date.current - 10)
    activity_with_session("Annulée pour moi", Date.current + 2, status: "cancelled")
    formation = activity_with_session("J'y forme", Date.current + 3, register: false)
    formation.update!(facilitator_ids: [ contact_of(@member).id ])
    assert_nil lire["activity"]

    inscrite = activity_with_session("J'y suis", Date.current + 8)
    assert_equal inscrite.id, lire["activity"]["id"]
  end

  test "My Semos: null while closed, « activate » without a wallet; the balance, this month's gain and its reason" do
    assert_nil lire["semos"], "Semos not open in my hubs: nothing to act on"

    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    assert_equal({ "state" => "activate" }, lire["semos"], "open, but my wallet is not: the charter opens it")

    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    wallet = SemosAccount.wallet_of(@member)
    ligne = Semos::Wallet.statement(wallet).find { _1.amount_cents.positive? }

    semos = lire["semos"]
    assert_equal "wallet", semos["state"]
    assert_equal wallet.balance_cents, semos["balance_cents"]
    assert_equal wallet.balance_cents, semos["month_gain_cents"], "the activation credit is this month's gain"
    assert_equal [ ligne.label, ligne.detail.presence ].compact.join(" · "), semos["month_gain_reason"]

    travel_to Time.zone.local(2026, 12, 2, 9, 0)
    semos = lire["semos"]
    assert_equal 0, semos["month_gain_cents"]
    assert_nil semos["month_gain_reason"]
  end

  test "New notebooks: two at most, the latest first, never a draft nor another hub's; none outside the association" do
    carnet!("La greffe pas à pas")
    travel 1.day
    mares = carnet!("Creuser une mare")
    travel 1.day
    haie = carnet!("Une haie nourricière")
    carnet!("Un brouillon", publish: false)
    autre = Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}")
    carnet!("D'un autre hub", hub: autre)

    carnets = lire["notebooks"]
    assert_equal [ haie.id, mares.id ], carnets.map { _1["id"] }
    assert_equal "Une haie nourricière", carnets.first["title"]
    assert_equal I18n.t("carnets.by", names: members(:two_member).name), carnets.first["authors"]
    assert_equal "/app/member/notebooks/#{haie.id}", carnets.first["url"]

    @member.member_enrollments.destroy_all
    assert_equal [], lire["notebooks"], "the Carnets screen is reserved to association members"
  end

  test "the herbarium: my lived activities and their stamps" do
    passee = activity_with_session("Greffe de printemps", Date.current - 30)
    herbier = lire["herbarium"]
    assert_equal 1, herbier["lived"]
    tampon = herbier["stamps"].sole
    assert_equal "Greffe de printemps", tampon["titre"]
    assert_equal 2026, tampon["annee"]
    assert_not tampon["a_cueillir"]
    assert_equal "/app/member/activities/#{passee.id}", tampon["lien"]
  end

  test "the thank-yous of the week, never a face absent from the directory" do
    lea = newcomer("Léa", city: "Namur")
    mission = Mission.create!(hub: @hub, title: "Chantier de Rhisnes", status: "completed", duration_kind: "one_off",
                              location_kind: "on_site", places: 4, first_step: "Venir")
    MissionThank.create!(mission: mission, from_member: lea, to_member: @member, note: "Ta soupe nous a sauvé la matinée.")
    merci = lire["mercis"].sole
    assert_equal "Léa", merci["de"]["prenom"]
    assert_nil merci["a"], "a thank-you to me says « toi »"
    assert_equal "Ta soupe nous a sauvé la matinée.", merci["note"]
    assert_equal "/app/member/missions/#{mission.id}", merci["mission"]["lien"]
    assert_equal "/app/member/directory/#{lea.id}", merci["de"]["lien"]
  end

  test "a thank-you between two other members: only the recipient's first name, even outside the directory" do
    lea = newcomer("Léa Exemple", city: "Namur")
    discret = newcomer("Sacha Discret", city: "Wavre", visible: false)
    discret.avatar_image.attach(io: StringIO.new(file_fixture("avatar.png").binread), filename: "avatar.png", content_type: "image/png")
    mission = Mission.create!(hub: @hub, title: "Chantier de Rhisnes", status: "completed", duration_kind: "one_off",
                              location_kind: "on_site", places: 4, first_step: "Venir")
    MissionThank.create!(mission: mission, from_member: lea, to_member: discret, note: "Merci pour les greffons.")
    merci = lire["mercis"].sole
    assert_equal({ "prenom" => "Sacha" }, merci["a"], "no full name, no photo, no link to a profile absent from the directory")

    lea.update!(visible_in_directory: false)
    MissionThank.create!(mission: mission, from_member: discret, to_member: @member, note: "Et pour la soupe.")
    de = lire["mercis"].map { _1["de"] }.find { _1["id"] == discret.id }
    assert_nil de["lien"], "no link to the profile of a member absent from the directory"
  end

  test "a garden holder who is not an association member goes to their designs, as in v1" do
    assert_not lire["vers_designs"]
    @member.member_enrollments.destroy_all
    design = Project.create!(hub: @hub, name: "Jardin des Tilleuls", kind: "design", creator: @user)
    contact = Contact.create!(hub: @hub, member: @member, kind: "person", first_name: "Porteur", last_name: "Fictif", email: @member.email)
    ProjectHolder.create!(project: design, contact: contact, primary: true)
    assert lire["vers_designs"]
  end

  test "while impersonating: no directory invitation, and its two gestures are refused" do
    cible = users(:two)
    cible.member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    MemberEnrollment.create!(member: cible.member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date) unless cible.member.asbl_member?
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    assert_equal cible, ImpersonationSession.order(:id).last.target_user

    assert_not lire["invitation_annuaire"]
    %w[directory_join directory_snooze].each do |geste|
      post "/api/v1/my/member_home/#{geste}", headers: ORIGINE
      assert_response :forbidden
      assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    end
    cible.member.reload
    assert_not cible.member.visible_in_directory
    assert_nil cible.member.directory_invite_snoozed_at
  end

  test "the directory invitation: join, or snooze it; same origin required" do
    @member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    assert lire["invitation_annuaire"]

    post "/api/v1/my/member_home/directory_join"
    assert_response :forbidden
    assert_not @member.reload.visible_in_directory

    post "/api/v1/my/member_home/directory_join", headers: ORIGINE
    assert_response :success
    assert @member.reload.visible_in_directory
    assert_not JSON.parse(response.body).dig("member_home", "invitation_annuaire")

    @member.update!(visible_in_directory: false)
    post "/api/v1/my/member_home/directory_snooze", headers: ORIGINE
    assert_response :success
    assert @member.reload.directory_invite_snoozed_at.present?
    assert_not JSON.parse(response.body).dig("member_home", "invitation_annuaire")
  end

  test "without a member record: 404 no_member; without a session: 401; a token without projecto: 403" do
    sans = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: sans, role: "member")
    sans.update_columns(member_id: nil) # an account without a member record
    sign_in_as sans
    get "/api/v1/my/member_home"
    assert_response :not_found
    assert_equal "no_member", JSON.parse(response.body).dig("error", "code")

    reset!
    get "/api/v1/my/member_home"
    assert_response :unauthorized

    jeton = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/member_home", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end
end
