require "test_helper"

# La fiche d'une personne (2026-10-06, d'après la fiche profil de Basecamp) :
# cliquer une @mention, un nom ou un avatar l'ouvre. Ici, ce que le serveur
# rend et à qui ; le panneau flottant lui-même est vérifié au banc système.
class PersonCardTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @moi.update!(first_name: "Michael", last_name: "Fiche")
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    @autre = User.create!(email_address: "mohammad-fiche@example.org", password: "secret123!",
                          first_name: "Mohammad", last_name: "Fichier", timezone: "Brussels",
                          away_from: Date.current - 1, away_until: Date.current + 6, away_message: "En formation")
    Membership.find_or_create_by!(user: @autre, hub: @hub)
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  test "la fiche d'une autre personne : nom, rôle, heure locale, absence, ping et ses chemins" do
    get person_card_path(@autre), xhr: true
    assert_response :success

    assert_select "[data-testid=person-card]" do
      assert_select "[data-testid=person-card-name]", text: "Mohammad Fichier"
      assert_select "[data-testid=person-card-role]", text: "Membre"
      assert_select "[data-testid=person-card-local-time]", text: /heure locale/
      assert_select "[data-testid=person-card-away]", text: /En formation/
      assert_select "form[action='#{pings_path}'] input[name='user_id'][value='#{@autre.id}']"
      assert_select "a[data-testid=person-card-activity][href='#{person_activity_report_path(person_id: @autre.id)}']", text: /Mohammad/
      assert_select "a[data-testid=person-card-assignments][href='#{person_assignments_report_path(person_id: @autre.id)}']"
      assert_select "a[data-testid=person-card-files][href='#{everything_files_path(person_id: @autre.id)}']"
      assert_select "[data-testid=person-card-self]", count: 0
    end
    assert_no_match(/<html/, response.body, "en fragment, pas de layout")
  end

  test "ma propre fiche : pas de ping, mais modifier mon profil et signaler une absence" do
    get person_card_path(@moi), xhr: true
    assert_response :success
    assert_select "[data-testid=person-card-role]", text: "Admin"
    assert_select "[data-testid=person-card-ping]", count: 0
    assert_select "a[data-testid=person-card-edit][href='#{account_path}']", text: "Modifier mon profil"
    assert_select "a[data-testid=person-card-away-link][href='#{preferences_account_path(anchor: 'absence')}']", text: "Signaler une absence"
    assert_select "a[data-testid=person-card-assignments]", text: "Mes tâches"
  end

  test "sans JavaScript, le lien mène à la fiche en page" do
    get person_card_path(@autre)
    assert_response :success
    assert_select "html [data-testid=person-card]"
  end

  test "une personne d'un autre hub n'a pas de fiche ici" do
    etranger = User.create!(email_address: "ailleurs-fiche@example.org", password: "secret123!", first_name: "Ailleurs")
    Membership.create!(user: etranger, hub: hubs(:catalunya))
    get person_card_path(etranger), xhr: true
    assert_response :not_found
  end

  test "dans un salon, l'auteur et la @mention ouvrent la fiche" do
    project = Project.create!(hub: @hub, name: "Cercle fiche", kind: "circle", creator: @moi)
    [ @moi, @autre ].each { |u| project.project_memberships.find_or_create_by!(user: u) }
    recording = project.install_tool!(kind: "campfire", name: "Salon", creator: @moi).root_recording
    ligne = recording.recordable.lines.create!(creator: @moi, rich_body: "<div>Merci @Mohammad Fichier pour la liste</div>")
    assert_equal [ @autre ], ligne.mentions.map(&:mentioned_user)

    get messagerie_salon_path(recording)
    assert_response :success
    html = Nokogiri::HTML4(response.body).css("##{ActionView::RecordIdentifier.dom_id(ligne)}").first

    mention = html.css("a[data-testid=mention-link]").first
    assert mention, "la @mention doit être un lien"
    assert_equal "@Mohammad Fichier", mention.text
    assert_equal person_card_path(@autre), mention["href"]
    assert mention.key?("data-person-card")
    assert_nil mention["target"], "une mention n'ouvre jamais un onglet"
    assert_match "Merci", html.css("[data-testid=campfire-line-body]").text

    assert html.css("a[data-testid=person-card-avatar][href='#{person_card_path(@moi)}']").any?, "l'avatar de l'auteur ouvre sa fiche"
    assert html.css("a[data-testid=person-card-link][href='#{person_card_path(@moi)}']").any?, "le nom de l'auteur ouvre sa fiche"
  end

  test "dans un ping en texte brut, la @mention ouvre la fiche" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    message = conv.ping_messages.create!(creator: @moi, body: "Salut @Mohammad, tu as vu ?")
    get messagerie_ping_path(conv)
    assert_response :success
    html = Nokogiri::HTML4(response.body).css("##{message.dom_id}").first
    mention = html&.css("a[data-testid=mention-link]")&.first
    assert mention, "la @mention doit être un lien"
    assert_equal person_card_path(@autre), mention["href"]
  end
end
