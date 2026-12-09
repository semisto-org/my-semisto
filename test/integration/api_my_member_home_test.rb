require "test_helper"

# v2, l'accueil de l'Espace Membre (GET /api/v1/my/member_home). Ce que ce banc
# gèle, d'après l'écran My Semisto (`MySemisto::DashboardController#show`, dont
# `MySemistoHomeTest` garde la vue) :
# - la scène : le salut du moment, la saison du mois (toujours « forêt
#   comestible »), le rendez-vous de la semaine, les trois strates et leurs
#   liens, les racines (depuis quand, effectif, commune) ;
# - un billet : jour, heures, lieu, au plus trois visages VISIBLES dans
#   l'annuaire, le compte des autres, le compte à rebours ;
# - les mercis de la semaine (« à toi » quand ils me sont adressés) et les
#   nouveaux visages, jamais un membre absent de l'annuaire ;
# - l'invitation à l'annuaire et ses deux gestes (même origine exigée) ;
# - seulement MA fiche membre ; sans fiche : 404 ; sans session : 401.
# Personnes fictives.
class ApiMyMemberHomeTest < ActionDispatch::IntegrationTest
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

  def activity_with_session(name, day, from: 9, to: 17, people: [])
    activity = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, academy_status: "confirmed")
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    ([ @member ] + people).each do |member|
      contact = Contact.find_or_create_by!(hub: @hub, member: member) do |c|
        c.kind = "person"
        c.first_name = member.name
        c.last_name = "Membre"
        c.email = member.email
      end
      Recording.compose!(bucket: activity, creator: @user, parent: list,
                         recordable: Participant.new(contact: contact, status: "registered"), title: member.name)
    end
    schedule = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule, title: "Séance",
                       recordable: ScheduleEntry.new(starts_at: day.in_time_zone.change(hour: from),
                                                     ends_at: day.in_time_zone.change(hour: to), location: "Yvoir"))
    activity
  end

  test "la scène : salut du matin, saison, strates et leurs liens, racines" do
    @member.update!(city: "Yvoir")
    member_enrollments(:one_wallonie).update!(joined_on: Date.new(2019, 3, 12), membership_type: "effectif")
    d = lire
    assert_equal "matin", d["moment"]
    scene = d["scene"]
    assert_equal "Mercredi 4 novembre", scene["date"]
    assert_equal I18n.t("my_semisto.home.greeting.matin", name: "One"), scene["salut"]
    assert_equal I18n.t("my_semisto.home.seasons.m11"), scene["saison"]
    assert_includes scene["saison"], "forêt comestible"
    assert_nil scene["prochain"]
    assert_equal %w[canopee arbustes herbacees], scene["strates"].map { _1["cle"] }
    assert_equal [ "/app/member/notebooks", "/app/member/missions", "/app/member/herbarium" ], scene["strates"].map { _1["lien"] }
    assert_equal I18n.t("my_semisto.home.strates.herbacees.next"), scene["strates"].last["detail"]
    assert_equal 12, scene["heures_de_jour"].size
    assert_equal 11, scene["mois"]
    assert_empty scene["etoiles"]
    assert_equal "Membre depuis mars 2019", scene["racines"]["principal"]
    assert_equal [ I18n.t("my_semisto.home.roots.effectif"), "Yvoir" ], scene["racines"]["details"]
    assert scene["racines"]["carte"]
  end

  test "la nuit, le ciel a ses étoiles" do
    travel_to Time.zone.local(2026, 11, 4, 23, 0)
    d = lire
    assert_equal "nuit", d["moment"]
    assert_equal 64, d["scene"]["etoiles"].size
    assert_equal I18n.t("my_semisto.home.greeting.nuit", name: "One"), d["scene"]["salut"]
  end

  test "un billet : jour, heures, lieu, trois visages visibles au plus, les autres comptés, le compte à rebours" do
    amis = [ newcomer("Léa", city: "Namur"), newcomer("Youssef", city: "Gembloux"), newcomer("Margot", city: "Ciney"),
             newcomer("Hugo", city: "Wavre", visible: false), newcomer("Inès", city: "Dinant") ]
    jour = Date.current + 4
    activite = activity_with_session("Welcome Day", jour, from: 9, to: 16, people: amis)
    billet = lire["billets"].sole
    assert_equal activite.id, billet["activite_id"]
    assert_equal "Welcome Day", billet["nom"]
    assert_equal jour.iso8601, billet["jour"]
    assert_equal "9h à 16h", billet["heures"]
    assert_equal "Yvoir", billet["lieu"]
    assert_equal 3, billet["visages"].size
    assert_not_includes billet["visages"].map { _1["nom"] }, "Hugo"
    assert_equal 2, billet["autres"]
    assert_equal 5, billet["inscrits"]
    assert_equal I18n.t("my_semisto.home.tickets.in_days", count: 4), billet["compte_a_rebours"]
    assert_equal "/app/member/activities/#{activite.id}", billet["lien"]
  end

  test "un rendez-vous dans la semaine se dit aussi dans la scène" do
    activity_with_session("Welcome Day", Date.current + 1)
    assert_equal I18n.t("my_semisto.home.next.line", when: I18n.t("my_semisto.home.next.tomorrow"), name: "Welcome Day"), lire["scene"]["prochain"]
  end

  test "les mercis de la semaine, puis les nouveaux visages, jamais un membre absent de l'annuaire" do
    lea = newcomer("Léa", city: "Namur")
    newcomer("Ancien", city: "Liège", joined: 200.days.ago.to_date)
    newcomer("Discret", city: "Wavre", visible: false)
    mission = Mission.create!(hub: @hub, title: "Chantier de Rhisnes", status: "completed", duration_kind: "one_off",
                              location_kind: "on_site", places: 4, first_step: "Venir")
    MissionThank.create!(mission: mission, from_member: lea, to_member: @member, note: "Ta soupe nous a sauvé la matinée.")
    d = lire
    merci = d["mercis"].sole
    assert_equal "Léa", merci["de"]["prenom"]
    assert_nil merci["a"], "un merci qui m'est adressé dit « toi »"
    assert_equal "Ta soupe nous a sauvé la matinée.", merci["note"]
    assert_equal "/app/member/missions/#{mission.id}", merci["mission"]["lien"]
    noms = d["nouveaux"].map { _1["nom"] }
    assert_includes noms, "Léa"
    assert_empty noms & %w[Ancien Discret]
    assert_equal "Namur", d["nouveaux"].find { _1["nom"] == "Léa" }["ville"]
    assert_equal "/app/member/directory/#{lea.id}", d["nouveaux"].find { _1["nom"] == "Léa" }["lien"]
  end

  test "un merci entre deux autres membres : du destinataire, seulement son prénom, même hors de l'annuaire" do
    lea = newcomer("Léa Exemple", city: "Namur")
    discret = newcomer("Sacha Discret", city: "Wavre", visible: false)
    discret.avatar_image.attach(io: StringIO.new(file_fixture("avatar.png").binread), filename: "avatar.png", content_type: "image/png")
    mission = Mission.create!(hub: @hub, title: "Chantier de Rhisnes", status: "completed", duration_kind: "one_off",
                              location_kind: "on_site", places: 4, first_step: "Venir")
    MissionThank.create!(mission: mission, from_member: lea, to_member: discret, note: "Merci pour les greffons.")
    merci = lire["mercis"].sole
    assert_equal({ "prenom" => "Sacha" }, merci["a"], "ni nom complet, ni photo, ni lien vers une fiche absente de l'annuaire")
    assert_equal "/app/member/directory/#{lea.id}", merci["de"]["lien"]

    discret.update!(visible_in_directory: false)
    lea.update!(visible_in_directory: false)
    MissionThank.create!(mission: mission, from_member: discret, to_member: @member, note: "Et pour la soupe.")
    de = lire["mercis"].map { _1["de"] }.find { _1["id"] == discret.id }
    assert_nil de["lien"], "pas de lien vers la fiche d'un membre absent de l'annuaire"
  end

  test "un porteur de jardin qui n'est pas membre de l'association part vers ses designs, comme en v1" do
    assert_not lire["vers_designs"]
    @member.member_enrollments.destroy_all
    design = Project.create!(hub: @hub, name: "Jardin des Tilleuls", kind: "design", creator: @user)
    contact = Contact.create!(hub: @hub, member: @member, kind: "person", first_name: "Porteur", last_name: "Fictif", email: @member.email)
    ProjectHolder.create!(project: design, contact: contact, primary: true)
    assert lire["vers_designs"]
  end

  test "en prise d'identité : ni invitation à l'annuaire, ni quête, et ses deux gestes sont refusés" do
    @member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    cible = users(:two)
    cible.member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    MemberEnrollment.create!(member: cible.member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date) unless cible.member.asbl_member?
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    assert_equal cible, ImpersonationSession.order(:id).last.target_user

    d = lire
    assert_not d["invitation_annuaire"]
    assert_nil d["quete"]
    %w[directory_join directory_snooze].each do |geste|
      post "/api/v1/my/member_home/#{geste}", headers: { "Origin" => "http://www.example.com" }
      assert_response :forbidden
      assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    end
    cible.member.reload
    assert_not cible.member.visible_in_directory
    assert_nil cible.member.directory_invite_snoozed_at
  end

  test "l'herbier vide, la quête en cours, le bocal fermé tant que les Semos ne sont pas ouverts" do
    d = lire
    assert_equal({ "vide" => true, "tampons" => [] }, d["herbier"])
    assert_equal "en_cours", d["quete"]["etat"]
    assert_equal WelcomeQuest::STEPS, d["quete"]["pas"].map { _1["cle"] }
    assert_equal({ "ouvert" => false }, d["bocal"])
    assert_nil d["nouvelles"]
    assert_equal [], d["sondages"]
  end

  test "le bocal : le solde et ses graines quand le portefeuille existe" do
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    bocal = lire["bocal"]
    assert bocal["ouvert"]
    assert bocal["portefeuille"]
    wallet = SemosAccount.wallet_of(@member)
    assert_equal wallet.balance_cents, bocal["solde_cents"]
    assert_equal [ (wallet.balance_cents / 100.0).ceil, 42 ].min, bocal["graines"].size
  end

  test "l'invitation à l'annuaire : m'y ajouter, ou la remettre à plus tard ; même origine exigée" do
    @member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    assert lire["invitation_annuaire"]

    post "/api/v1/my/member_home/directory_join"
    assert_response :forbidden
    assert_not @member.reload.visible_in_directory

    post "/api/v1/my/member_home/directory_join", headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    assert @member.reload.visible_in_directory
    assert_not JSON.parse(response.body).dig("member_home", "invitation_annuaire")

    @member.update!(visible_in_directory: false)
    post "/api/v1/my/member_home/directory_snooze", headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    assert @member.reload.directory_invite_snoozed_at.present?
    assert_not JSON.parse(response.body).dig("member_home", "invitation_annuaire")
  end

  # Repris de `PublicPollTest` : l'accueil v1 renvoie vers l'écran React, qui lit ce champ.
  test "les sondages où je suis invité·e, jusqu'à ce que j'y aie répondu" do
    poll = @hub.polls.new(kind: "dates", title: "Journée de greffe", closes_on: Date.current + 10)
    poll.apply({}, rows: [ { date: "2026-11-14", start_time: "09:00" } ], member_ids: [ @member.id ])

    sondages = lire["sondages"]
    assert_equal [ [ poll.id, "Journée de greffe" ] ], sondages.map { _1.values_at("id", "titre") }
    assert_equal Rails.application.routes.url_helpers.public_poll_path(poll.token), sondages.first["lien"]

    poll.responses.new(member: @member).record!(name: @member.display_name, values: { poll.items.first.id => "yes" })
    assert_empty lire["sondages"], "répondre éteint le rappel"
  end

  test "sans fiche membre : 404 no_member ; sans session : 401 ; un jeton sans projecto : 403" do
    sans = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: sans, role: "member")
    sans.update_columns(member_id: nil) # un compte sans fiche membre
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
