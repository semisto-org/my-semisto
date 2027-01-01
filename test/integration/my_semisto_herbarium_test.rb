require "test_helper"

# 2026-11-04 — MON HERBIER (refonte « forêt comestible ») : un tampon par
# activité vécue, rangé par année, et les cercles vides des rendez-vous à venir.
class MySemistoHerbariumTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # les pièces du décor sont datées de 2026
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member)
    @user = users(:one)
    @hub = hubs(:wallonie)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def contact
    @contact ||= Contact.find_or_create_by!(hub: @hub, member: @member) do |c|
      c.kind = "person"
      c.first_name = "One"
      c.last_name = "Membre"
      c.email = @member.email
    end
  end

  def activity(name, day, status: "registered", academy_status: "done")
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, academy_status: academy_status,
                              starts_on: day, ends_on: day)
    list = project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: status), title: "One")
    project
  end

  def mission(title, starts_on:, status: "open")
    m = Mission.create!(hub: @hub, title: title, status: status, duration_kind: "one_off", location_kind: "on_site",
                        places: 5, first_step: "Venir", starts_on: starts_on)
    a = MissionAssignment.new(mission: m, member: @member, status: "active", engagement_accepted_at: Time.current - 30.days)
    a.save!(validate: false)
    m
  end

  test "un tampon par activité vécue, rangé par année ; les rendez-vous à venir restent à cueillir" do
    registry = activity("Greffer ses fruitiers", Date.new(2025, 3, 15))
    size = activity("Taille des petits fruits", Date.current - 10)
    welcome = activity("Welcome Day", Date.current + 4, academy_status: "confirmed")
    rhisnes = mission("Chantier de plantation à Rhisnes", starts_on: Date.current - 20)
    sign_in_portal
    get "/my/herbarium"
    assert_response :success

    assert_select "[data-testid=herbier-compteurs]", text: /3\s+tampons cueillis/
    assert_select "[data-testid=herbier-annee-2025] a[data-testid=herbier-tampon][href='/academy/#{registry.id}']" do
      assert_select ".hb-stamp__year", "2025"
      assert_select ".hb-stamp__title", "Greffer ses fruitiers"
    end
    assert_select "[data-testid=herbier-annee-#{Date.current.year}]" do
      assert_select "a.hb-stamp--academy[href='/academy/#{size.id}']"
      assert_select "a.hb-stamp--heroes[href='/missions/#{rhisnes.id}']"
    end
    assert_select "[data-testid=herbier-section-a-cueillir] a[data-testid=herbier-a-cueillir][href='/academy/#{welcome.id}']",
                  text: /#{Regexp.escape(I18n.t("my_semisto.herbarium.collect_on", date: I18n.l(welcome.starts_on, format: "%-d %B")))}/
  end

  test "ni une activité annulée, ni une inscription annulée, ni un simple accès de formateur ne laissent de tampon" do
    activity("Annulée", Date.current - 5, academy_status: "cancelled")
    activity("Désinscrit", Date.current - 5, status: "cancelled")
    activity("En attente", Date.current - 5, status: "waitlist")
    led = Project.create!(hub: @hub, name: "Animée", kind: "academy", creator: @user, academy_status: "done",
                             starts_on: Date.current - 5, ends_on: Date.current - 5, access_contact_ids: [ contact.id ])
    herbarium = MySemisto::Herbarium.new(@member)
    assert herbarium.empty?, herbarium.collected.map(&:title).inspect
    assert led

    sign_in_portal
    get "/my/herbarium"
    assert_select "[data-testid=herbier-vide]"
    assert_select "[data-testid=herbier-tampon]", 0
  end

  test "une mission archivée garde son tampon, sans lien" do
    mission("Vieille mission", starts_on: Date.current - 40, status: "archived")
    sign_in_portal
    get "/my/herbarium"
    assert_select "div[data-testid=herbier-tampon].hb-stamp--heroes", text: /Vieille mission/
    assert_select "a[data-testid=herbier-tampon]", 0
  end

  test "l'accueil montre le bandeau de l'herbier ; les herbacées y mènent" do
    activity("Taille des petits fruits", Date.current - 10)
    activity("Welcome Day", Date.current + 4, academy_status: "confirmed")
    sign_in_portal
    get "/my"
    assert_select "[data-testid=accueil-herbier]" do
      assert_select "[data-controller~=herbarium-strip] [data-testid=herbier-tampon]", 1
      assert_select "[data-controller~=herbarium-strip] [data-testid=herbier-a-cueillir]", 1
      assert_select "a[data-testid=accueil-herbier-ouvrir][href='/herbarium']"
    end
    assert_select "[data-testid=accueil-strate-herbacees] a[href='/herbarium']", text: /1 activité vécue/
  end

  test "un herbier vide invite à vivre une première activité" do
    sign_in_portal
    get "/my"
    assert_select "[data-testid=accueil-herbier] [data-testid=herbier-vide]"
    assert_select "[data-testid=accueil-herbier-ouvrir]", 0
  end

  test "la carte de membre reprend les tampons de l'herbier" do
    activity("Taille des petits fruits", Date.current - 10)
    mission("Chantier de plantation à Rhisnes", starts_on: Date.current - 20)
    sign_in_portal
    get "/my/card"
    assert_select ".mc__stamp--academy[title=?]", "Taille des petits fruits"
    assert_select ".mc__stamp--heroes[title=?]", "Chantier de plantation à Rhisnes"
  end

  test "la page Mes activités mène à l'herbier" do
    activity("Taille des petits fruits", Date.current - 10)
    sign_in_portal
    get "/my/academy"
    assert_select "a[data-testid=academy-herbier][href='/herbarium']"
  end

  test "sur le host dédié, l'herbier ne fuit aucun chemin /my" do
    previous = ENV["MY_SEMISTO_HOST"]
    ENV["MY_SEMISTO_HOST"] = "my.semisto.example"
    host! "my.semisto.example"
    activity("Taille des petits fruits", Date.current - 10)
    get "/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    get "/herbarium"
    assert_response :success
    %w[href="/my/ href="/my" action="/my/ action="/my"].each { assert_not_includes response.body, _1 }
    get root_path(ancienne: 1)
    %w[href="/my/ href="/my"].each { assert_not_includes response.body, _1 }
  ensure
    previous.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = previous
  end
end
