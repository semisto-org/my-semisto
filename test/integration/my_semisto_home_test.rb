require "test_helper"

# 2026-11-04 — L'ACCUEIL VIVANT de l'Espace Membre (refonte « forêt
# comestible », v2 validée par Michael). La scène suit l'heure, les strates
# sont épinglées sur l'illustration, les racines disent l'adhésion ; puis les
# billets, le bocal de Semos, les mercis de la semaine et les nouveaux visages.
class MySemistoHomeTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member)
    @other = members(:two_member)
    @user = users(:one)
    @hub = hubs(:wallonie)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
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

  def newcomer(name, city:, joined: 3.days.ago.to_date, visible: true)
    m = Member.create!(name: name, email: "#{name.parameterize}@exemple.be", city: city, visible_in_directory: visible)
    MemberEnrollment.create!(member: m, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: joined)
    m
  end

  # ── Le moment de la journée ─────────────────────────────────────────────
  test "le ciel suit l'heure : matin, journée, soir, nuit" do
    day = Time.zone.local(2026, 11, 4)
    assert_equal :nuit, MySemisto::Home.moment(day.change(hour: 4))
    assert_equal :matin, MySemisto::Home.moment(day.change(hour: 5))
    assert_equal :journee, MySemisto::Home.moment(day.change(hour: 12))
    assert_equal :soir, MySemisto::Home.moment(day.change(hour: 18))
    assert_equal :nuit, MySemisto::Home.moment(day.change(hour: 22))
  end

  test "la nuit, des étoiles et des lucioles ; le matin, ni l'un ni l'autre" do
    sign_in_portal
    get "/my", params: { moment: "nuit" }
    assert_select "[data-testid=accueil-scene][data-moment=nuit]"
    assert_select ".mh-star", 64
    assert_select ".mh-fly", 7
    assert_select "#accueil-salut", text: I18n.t("my_semisto.home.greeting.nuit", name: "One")

    get "/my", params: { moment: "matin" }
    assert_select "[data-testid=accueil-scene][data-moment=matin]"
    assert_select ".mh-star", 0
    assert_select "#accueil-salut", text: I18n.t("my_semisto.home.greeting.matin", name: "One")
  end

  test "un moment inconnu est ignoré" do
    sign_in_portal
    get "/my", params: { moment: "eclipse" }
    assert_response :success
    assert_select "[data-testid=accueil-scene][data-moment=?]", MySemisto::Home.moment.to_s
  end

  # ── Les strates, la saison et les racines ───────────────────────────────
  test "les trois strates sont épinglées sur la forêt comestible, la saison dit le mois" do
    sign_in_portal
    get "/my"
    %w[canopee arbustes herbacees].each { assert_select "[data-testid=accueil-strate-#{_1}]" }
    assert_select "[data-testid=accueil-strate-herbacees]", text: /#{I18n.t("my_semisto.home.strates.herbacees.next")}/
    assert_select "[data-testid=accueil-saison]", text: /#{Regexp.escape(I18n.t("my_semisto.home.seasons.m#{Date.current.month}"))}/
    assert_select "ol.mh-months li", 12
    assert_select "ol.mh-months li[aria-current=date]", 1
  end

  test "toutes les saisons parlent de forêt comestible, jamais de forêt seule" do
    (1..12).each do |month|
      text = I18n.t("my_semisto.home.seasons.m#{month}")
      assert_match "forêt comestible", text
      assert_equal text.scan("forêt").size, text.scan("forêt comestible").size, "m#{month} : « forêt » seule"
    end
  end

  test "les racines disent depuis quand on est membre, effectif, et sa commune" do
    @member.update!(city: "Yvoir")
    member_enrollments(:one_wallonie).update!(joined_on: Date.new(2019, 3, 12), membership_type: "effectif")
    sign_in_portal
    get "/my"
    assert_select "[data-testid=accueil-racines]", text: /Membre depuis mars 2019/
    assert_select "[data-testid=accueil-racines]", text: /#{I18n.t("my_semisto.home.roots.effectif")}/
    assert_select "[data-testid=accueil-racines]", text: /Yvoir/
  end

  # ── Les billets ─────────────────────────────────────────────────────────
  test "un billet : la date sur la souche, les heures, le lieu, les visages et le compte à rebours" do
    friends = [ newcomer("Léa", city: "Namur"), newcomer("Youssef", city: "Gembloux"),
                newcomer("Margot", city: "Ciney"), newcomer("Hugo", city: "Wavre", visible: false),
                newcomer("Inès", city: "Dinant") ]
    day = Date.current + 4
    activity_with_session("Welcome Day", day, from: 9, to: 16, people: friends)
    sign_in_portal
    get "/my"
    assert_select "[data-testid=accueil-billet]", 1 do
      assert_select ".mh-ticket__day", day.day.to_s
      assert_select ".mh-ticket__title", "Welcome Day"
      assert_select ".mh-ticket__meta", text: /9h à 16h · Yvoir/
      assert_select ".mh-faces .mh-face:not(.mh-face--more)", 3
      # 5 autres inscrits, 3 visages montrés : « +2 », la personne invisible comprise.
      assert_select ".mh-face--more", "+2"
      assert_select ".mh-countdown", I18n.t("my_semisto.home.tickets.in_days", count: 4)
    end
    assert_select ".mh-face[title=Hugo]", 0
  end

  test "un rendez-vous dans la semaine se dit aussi dans la scène" do
    activity_with_session("Welcome Day", Date.current + 1)
    sign_in_portal
    get "/my"
    assert_select "[data-testid=accueil-saison]",
                  text: /#{Regexp.escape(I18n.t("my_semisto.home.next.line", when: I18n.t("my_semisto.home.next.tomorrow"), name: "Welcome Day"))}/
  end

  # ── Les mercis et les nouveaux visages ──────────────────────────────────
  test "les mercis de la semaine, puis les nouveaux visages de l'annuaire" do
    lea = newcomer("Léa", city: "Namur")
    newcomer("Ancien", city: "Liège", joined: 200.days.ago.to_date)
    newcomer("Discret", city: "Wavre", visible: false)
    mission = Mission.create!(hub: @hub, title: "Chantier de Rhisnes", status: "completed", duration_kind: "one_off",
                              location_kind: "on_site", places: 4, first_step: "Venir")
    MissionThank.create!(mission: mission, from_member: lea, to_member: @member, note: "Ta soupe nous a sauvé la matinée.")
    sign_in_portal
    get "/my"
    assert_select "[data-testid=accueil-merci]", 1 do
      assert_select ".mh-thank__who", text: /Léa à toi/
      assert_select "blockquote", text: "« Ta soupe nous a sauvé la matinée. »"
      assert_select "a.mh-thank__mission[href=?]", "/missions/#{mission.id}"
    end
    assert_select "[data-testid=accueil-nouveaux]" do
      assert_select "[data-testid=accueil-nouveau]", text: /Léa/
      assert_select "[data-testid=accueil-nouveau]", text: /Ancien|Discret/, count: 0
    end
  end

  test "sans merci, les nouveaux visages prennent la place à côté du bocal" do
    sign_in_portal
    get "/my"
    assert_select "[data-testid=accueil-mercis]", 0
    assert_select ".mh-duo [data-testid=accueil-nouveaux].mh-community--compact"
  end

  # ── Le bocal ────────────────────────────────────────────────────────────
  test "le bocal : une graine par Semos, plafonnée" do
    helper = Object.new.extend(MySemistoHomeHelper)
    assert_empty helper.my_semisto_home_seeds(0)
    assert_equal 5, helper.my_semisto_home_seeds(500).size
    assert_equal 13, helper.my_semisto_home_seeds(1250).size
    assert_equal MySemistoHomeHelper::SEEDS, helper.my_semisto_home_seeds(1_000_000).size
    assert_equal helper.my_semisto_home_seeds(700), helper.my_semisto_home_seeds(700), "toujours aux mêmes places"
  end

  # ── Le host dédié (my.semisto.org) ──────────────────────────────────────
  test "tout allumé, l'accueil ne fuit aucun chemin /my sur le host dédié" do
    previous = ENV["MY_SEMISTO_HOST"]
    ENV["MY_SEMISTO_HOST"] = "my.semisto.example"
    host! "my.semisto.example"
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    lea = newcomer("Léa", city: "Namur")
    activity_with_session("Welcome Day", Date.current + 3, people: [ lea ])
    mission = Mission.create!(hub: @hub, title: "Chantier", status: "completed", duration_kind: "one_off",
                              location_kind: "on_site", places: 4, first_step: "Venir")
    MissionThank.create!(mission: mission, from_member: lea, to_member: @member, note: "Merci !")

    get "/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    get root_path(ancienne: 1)
    assert_response :success
    %w[accueil-billet accueil-merci accueil-nouveau semos-wallet-card].each { assert_select "[data-testid=#{_1}]" }
    %w[href="/my/ href="/my" action="/my/ action="/my"].each do |leak|
      assert_not_includes response.body, leak, "un chemin préfixé /my fuit sur le host dédié (#{leak})"
    end
    assert_select "a[href=?]", "/semos/send"
    assert_select "a[href=?]", "/missions/#{mission.id}"
  ensure
    previous.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = previous
  end
end
