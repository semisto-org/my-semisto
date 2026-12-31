require "test_helper"

# 2026-11-04 — LA CARTE DE MEMBRE animée (refonte « forêt comestible ») :
# recto à l'image du membre (plante, couleur de fruit, phrase), verso avec
# l'adhésion, le QR de sa fiche et ses tampons.
class MySemistoMemberCardTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member)
    @user = users(:one)
    @hub = hubs(:wallonie)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def lived_activity(name, day)
    activity = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, academy_status: "done",
                               starts_on: day, ends_on: day)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = Contact.find_or_create_by!(hub: @hub, member: @member) do |c|
      c.kind = "person"
      c.first_name = "One"
      c.last_name = "Membre"
      c.email = @member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: "One")
  end

  test "la carte : le recto dit qui, depuis quand, son numéro ; le verso porte le QR de sa fiche" do
    @member.update!(visible_in_directory: true)
    member_enrollments(:one_wallonie).update!(joined_on: Date.new(2019, 3, 12), membership_type: "effectif")
    sign_in_portal
    get "/my/card"
    assert_response :success
    assert_select "[data-testid=profile-tab-card][aria-current]"
    assert_select "[data-testid=carte-recto].mc-fruit--plum" do
      assert_select ".mc__name", "One"
      assert_select ".mc__meta", text: /#{I18n.t("my_semisto.card.effectif")}/
      assert_select ".mc__meta", text: /Depuis 2019/
      assert_select ".mc__meta", text: /N° #{format("%04d", @member.id)}/
      assert_select "img.mc__plant--pommier"
      assert_select ".mc__phrase[hidden]"
    end
    assert_select "[data-testid=carte-verso]" do
      assert_select "svg.mc-qr path"
      assert_select "dd", text: /#{@hub.name}/
    end
  end

  test "absent de l'annuaire, pas de QR : la carte dit pourquoi" do
    @member.update!(visible_in_directory: false)
    sign_in_portal
    get "/my/card"
    assert_select "svg.mc-qr", 0
    assert_select ".mc__qr-box--off", I18n.t("my_semisto.card.back.qr_off")
  end

  test "à son image : plante, couleur de fruit, phrase et verso s'enregistrent" do
    sign_in_portal
    patch "/my/card", params: { member: { card_plant: "alisma", card_fruit: "raspberry",
                                          card_phrase: "  « Je plante pour mes petits-enfants. »  ",
                                          card_show_stamps: "0", card_show_semos: "1" } }
    assert_redirected_to "/my/card"
    @member.reload
    assert_equal "alisma", @member.card_plant
    assert_equal "raspberry", @member.card_fruit
    assert_equal "Je plante pour mes petits-enfants.", @member.card_phrase, "les guillemets sont ceux de la carte"
    assert_not @member.card_show_stamps
    assert @member.card_show_semos

    follow_redirect!
    assert_select "[data-testid=carte-recto].mc-fruit--raspberry" do
      assert_select "img.mc__plant--alisma"
      assert_select ".mc__phrase:not([hidden])", "« Je plante pour mes petits-enfants. »"
    end
    assert_select ".mc__stamps[hidden]"
    assert_select "input[type=radio][name='member[card_fruit]'][value=raspberry][checked]"
  end

  test "une plante ou une couleur inconnue est refusée" do
    sign_in_portal
    patch "/my/card", params: { member: { card_plant: "cactus", card_fruit: "plum" } }
    assert_response :unprocessable_entity
    assert_equal "pommier", @member.reload.card_plant
    patch "/my/card", params: { member: { card_phrase: "x" * 91 } }
    assert_response :unprocessable_entity
  end

  test "les tampons : une activité vécue, un badge Food Forest Heroes" do
    lived_activity("Taille des fruitiers", Date.current - 20)
    MemberBadge.award!(@member, "semeur")
    sign_in_portal
    get "/my/card"
    assert_select ".mc__stamps:not([hidden])" do
      assert_select ".mc__stamp--academy[title=?]", "Taille des fruitiers"
      assert_select ".mc__stamp--heroes[title=?]", I18n.t("missions.journey.badge_names.semeur")
    end
  end

  test "la cotisation qui couvre aujourd'hui se lit au verso, sinon « à régler »" do
    sign_in_portal
    get "/my/card"
    assert_select "[data-testid=carte-verso] dd", I18n.t("my_semisto.card.back.fee_to_settle")

    year_end = Date.current.end_of_year
    MembershipFee.create!(hub: @hub, member_enrollment: member_enrollments(:one_wallonie), structure: structures(:semisto_asbl),
                          amount_cents: 2500, starts_on: Date.current.beginning_of_year, ends_on: year_end,
                          status: "paid", paid_at: Time.current, source: "paid_online")
    get "/my/card"
    assert_select "[data-testid=carte-verso] dd",
                  I18n.t("my_semisto.card.back.valid_until", date: I18n.l(year_end, format: "%-d %B %Y"))
  end

  test "les racines de l'accueil mènent à la carte" do
    sign_in_portal
    get "/my"
    assert_select "[data-testid=accueil-carte][href='/card']"
  end

  test "sans adhésion à l'ASBL, pas de carte" do
    # Un porteur de jardin (Design Lab) sans adhésion : le portail lui est
    # ouvert, la carte de membre non.
    member = Member.for_email!("porteur@exemple.be", name: "Jean Porteur")
    design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user, access: "all_access")
    contact = @hub.contacts.create!(kind: "person", first_name: "Jean", last_name: "Porteur", email: member.email, member: member)
    ProjectHolder.create!(project: design, contact: contact, primary: true)
    sign_in_portal(member)
    get "/my/card"
    assert_redirected_to "/my/designs"
  end

  test "sur le host dédié, la carte ne fuit aucun chemin /my" do
    previous = ENV["MY_SEMISTO_HOST"]
    ENV["MY_SEMISTO_HOST"] = "my.semisto.example"
    host! "my.semisto.example"
    @member.update!(visible_in_directory: true)
    get "/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    get "/card"
    assert_response :success
    %w[href="/my/ href="/my" action="/my/ action="/my"].each do |leak|
      assert_not_includes response.body, leak
    end
    assert_select "form[action='/card']"
  ensure
    previous.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = previous
  end
end
