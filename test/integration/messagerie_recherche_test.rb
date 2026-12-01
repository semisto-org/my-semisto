require "test_helper"

# Rechercher dans un canal de la Messagerie (#1446) : les messages d'UN salon ou
# d'UNE conversation qui contiennent tous les mots, accents et casse ignorés ;
# un résultat rouvre le canal sur le message, même ancien.
class MessagerieRechercheTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @moi
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @autre)
    @projet.project_memberships.create!(user: @autre)
    @projet.project_memberships.create!(user: @moi)
    @salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    @lignes = @salon.recordable.lines
  end

  test "trouve les messages qui contiennent tous les mots, sans tenir compte des accents" do
    vise = @lignes.create!(creator: @autre, body: "La Pépinière livre les poiriers jeudi")
    @lignes.create!(creator: @autre, body: "La pepiniere est fermée lundi")
    @lignes.create!(creator: @moi, body: "Rien à voir")

    get messagerie_salon_recherche_path(@salon, q: "PEPINIERE poiriers")
    assert_response :success
    resultats = css_select("[data-testid=messagerie-resultat]")
    assert_equal 1, resultats.size
    assert_includes resultats.first["href"], "autour=#{vise.id}"
    assert_includes resultats.first["href"], "#campfire_line_#{vise.id}"
    # Le surlignage garde le texte d'origine, accents compris.
    assert_select "[data-testid=messagerie-resultat-extrait] mark", text: "Pépinière"
    assert_select "[data-testid=messagerie-resultat-extrait] mark", text: "poiriers"
  end

  test "les plus récents d'abord, et le filtre « De : »" do
    ancien = @lignes.create!(creator: @autre, body: "compost du lundi", created_at: 3.days.ago)
    recent = @lignes.create!(creator: @moi, body: "compost du mardi", created_at: 1.day.ago)

    get messagerie_salon_recherche_path(@salon, q: "compost")
    hrefs = css_select("[data-testid=messagerie-resultat]").map { |a| a["href"] }
    assert_equal [ recent.id, ancien.id ], hrefs.map { |h| h[/autour=(\d+)/, 1].to_i }
    assert_select "[data-testid=messagerie-recherche-de] option", 3

    get messagerie_salon_recherche_path(@salon, q: "compost", de: @autre.id)
    assert_equal 1, css_select("[data-testid=messagerie-resultat]").size
    assert_includes css_select("[data-testid=messagerie-resultat]").first["href"], "autour=#{ancien.id}"
  end

  test "le frame seul se rend sur une requête du champ" do
    @lignes.create!(creator: @autre, body: "haie fruitière")
    get messagerie_salon_recherche_path(@salon, q: "haie"), headers: { "Turbo-Frame" => "messagerie_resultats" }
    assert_response :success
    assert_select "turbo-frame#messagerie_resultats [data-testid=messagerie-resultat]", 1
    assert_select "[data-testid=messagerie-sommaire]", 0
  end

  test "sans mot, une invite ; sans résultat, un message" do
    get messagerie_salon_recherche_path(@salon)
    assert_select "[data-testid=messagerie-recherche-invite]"
    get messagerie_salon_recherche_path(@salon, q: "introuvable")
    assert_select "[data-testid=messagerie-recherche-aucun]"
  end

  test "un ancien message hors des 100 dernières lignes est chargé autour de lui" do
    base = 10.days.ago
    vieux = @lignes.create!(creator: @autre, body: "le tout premier message", created_at: base)
    120.times { |i| @lignes.create!(creator: @autre, body: "bavardage #{i}", created_at: base + (i + 1).minutes) }

    get messagerie_salon_path(@salon)
    assert_select "#campfire_line_#{vieux.id}", 0
    assert_select "[data-testid=messagerie-fenetre-ancienne]", 0

    get messagerie_salon_path(@salon, autour: vieux.id)
    assert_select "#campfire_line_#{vieux.id}", 1
    assert_select "[data-testid=messagerie-fenetre-ancienne]"
    assert_select "[data-testid=campfire-line]", 60 # lui et les 59 suivants : rien n'existe avant lui
  end

  test "dans un message direct aussi, avec l'ancre du message" do
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    message = conversation.ping_messages.create!(creator: @autre, body: "Le devis de l'Érable est prêt")

    get messagerie_ping_recherche_path(conversation, q: "erable")
    assert_response :success
    lien = css_select("[data-testid=messagerie-resultat]")
    assert_equal 1, lien.size
    assert_includes lien.first["href"], "#ping_message_#{message.id}"

    get messagerie_ping_path(conversation)
    assert_select "#ping_messages[data-controller~=anchor]"
  end

  test "la loupe est dans l'en-tête du salon et du message direct" do
    get messagerie_salon_path(@salon)
    assert_select "[data-testid=messagerie-recherche-canal][href=?]", messagerie_salon_recherche_path(@salon)
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    get messagerie_ping_path(conversation)
    assert_select "[data-testid=messagerie-recherche-canal][href=?]", messagerie_ping_recherche_path(conversation)
  end

  test "isolation : ni un salon qu'on ne peut pas ouvrir, ni la conversation d'autrui, ni un autre hub" do
    # Toute la maison lit les projets du hub, sauf les sessions Academy.
    ferme = Project.create!(hub: @hub, name: "Fermé", kind: "academy", creator: @moi, access: "invite_only")
    ferme.project_memberships.create!(user: @moi)
    salon_ferme = ferme.install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    secret = salon_ferme.recordable.lines.create!(creator: @moi, body: "secret")
    tiers = User.create!(email_address: "tiers-recherche@terranova.test", password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    privee = PingConversation.one_on_one(hub: @hub, users: [ @moi, tiers ])
    privee.ping_messages.create!(creator: tiers, body: "secret")
    ailleurs = Hub.where.not(id: @hub.id).first
    loin = Project.create!(hub: ailleurs, name: "Ailleurs", kind: "circle", creator: @moi)
    salon_loin = loin.install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    @lignes.create!(creator: @moi, body: "secret de polichinelle")

    # Vu par un MEMBRE (l'admin du hub ouvre tous les projets).
    sign_in_as @autre
    post switch_hub_path(@hub)

    get messagerie_salon_recherche_path(salon_ferme, q: "secret")
    assert_response :not_found

    get messagerie_ping_recherche_path(privee, q: "secret")
    assert_response :not_found

    get messagerie_salon_recherche_path(salon_loin, q: "secret")
    assert_response :not_found

    # Le salon commun ne rend que SES lignes, et un `autour` qui désigne une
    # ligne d'un autre salon ne charge rien.
    get messagerie_salon_recherche_path(@salon, q: "secret")
    assert_equal 1, css_select("[data-testid=messagerie-resultat]").size
    get messagerie_salon_path(@salon, autour: secret.id)
    assert_select "[data-testid=messagerie-fenetre-ancienne]", 0
    assert_select "#campfire_line_#{secret.id}", 0
  end
end
