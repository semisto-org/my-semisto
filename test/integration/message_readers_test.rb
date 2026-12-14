require "test_helper"

# Qui a consulté la page d'un message (Michael, 2026-10-09). La trace est `Read`
# (posée par `Recording#mark_read!` à l'ouverture) : `created_at` dit la
# première consultation, `read_at` la dernière.
class MessageReadersTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @auteur = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Cercle lecteurs", kind: "circle",
                              access: "all_access", creator: @admin)
    @board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    @message = Recording.compose!(bucket: @projet, creator: @auteur, parent: @board,
                                  recordable: Message.new, title: "Assemblée de novembre")
    @lectrice = User.create!(email_address: "lectrice@example.com", full_name: "Léa Lectrice", password: "secret123")
    @absent = User.create!(email_address: "absent@example.com", full_name: "Abel Absent", password: "secret123")
    [ @lectrice, @absent ].each { |u| @hub.memberships.create!(user: u, role: "member") }
    [ @admin, @auteur, @lectrice, @absent ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
  end

  # La page v1 d'un message d'un projet ordinaire est celle de l'app React (#293) ; « Vu par » s'y prouve dans
  # `api_fil_gestes_commentaire_test` et `FilDuRecording.test.tsx`. Seuls les tests de la page v1 passent
  # le projet en session Academy, la seule dont la page est encore servie ; les tests de modèle restent
  # sur un projet ordinaire.
  def en_session_academy! = @projet.update_columns(kind: "academy")

  def connecte(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  test "vus : les lecteurs dans l'ordre de première lecture, sans l'auteur ; pas_vus : les membres restants" do
    travel_to(2.days.ago) { @message.mark_read!(@lectrice) }
    @message.mark_read!(@admin)
    @message.mark_read!(@auteur)
    @message.mark_read!(@lectrice) # une seconde visite ne change pas la première date

    lecteurs = RecordingReaders.new(@message)
    assert_equal [ @lectrice, @admin ], lecteurs.vus.map(&:user)
    lea = lecteurs.vus.first
    assert_operator lea.first_seen_at, :<, 1.day.ago
    assert_operator lea.last_seen_at, :>, 1.minute.ago
    assert_equal [ @absent ], lecteurs.pas_vus
  end

  test "Nova n'est ni lectrice ni attendue" do
    nova = User.nova
    @projet.project_memberships.find_or_create_by!(user: nova)
    @message.mark_read!(nova)

    lecteurs = RecordingReaders.new(@message)
    refute_includes lecteurs.vus.map(&:user), nova
    refute_includes lecteurs.pas_vus, nova
  end

  test "au QG, on attend le hub entier, pas seulement les membres du projet" do
    hq = @hub.ensure_hq!(@admin)
    tableau = (hq.tools.find_by(kind: "message_board") || hq.install_tool!(kind: "message_board", name: "Annonces", creator: @admin)).root_recording
    annonce = Recording.compose!(bucket: hq, creator: @admin, parent: tableau, recordable: Message.new, title: "Annonce à tous")
    refute hq.members.include?(@absent)

    assert_includes RecordingReaders.new(annonce).pas_vus, @absent
  end

  # Le QG pourrait compter 30 à 50 personnes (Michael, 2026-10-09).
  test "cinquante membres : le bloc reste lisible et ses requêtes ne suivent pas la foule" do
    requetes_du_bloc = lambda do
      n = 0
      compteur = ->(*, payload) { n += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(compteur, "sql.active_record") do
        lecteurs = RecordingReaders.new(@message)
        (lecteurs.vus.map(&:user) + lecteurs.pas_vus).each { |u| u.avatar.attached? }
      end
      n
    end
    ajoute = lambda do |range|
      range.each do |i|
        u = User.create!(email_address: "foule#{i}@example.com", full_name: "Foule #{i}", password: "secret123")
        @hub.memberships.create!(user: u, role: "member")
        @projet.project_memberships.create!(user: u)
        @message.mark_read!(u) if i.even?
      end
    end
    ajoute.call(0...2)
    peu = requetes_du_bloc.call
    ajoute.call(2...48)
    assert_equal peu, requetes_du_bloc.call, "le bloc fait autant de requêtes pour 52 membres que pour 4"

    en_session_academy!
    connecte @lectrice
    get message_path(@message)
    assert_select "[data-testid=readers] summary", text: /Vu par 25 personnes · 26 pas encore/
    assert_select "[data-testid=reader-seen]", count: 25
    assert_select "[data-testid=reader-unseen]", count: 26
    assert_select "[data-testid=readers-bar]", text: /\+19/
  end

  test "ouvrir la page marque la lecture et affiche le bloc" do
    en_session_academy!
    connecte @lectrice
    get message_path(@message)
    assert_response :success
    assert @message.read_by?(@lectrice)
    assert_select "[data-testid=readers] summary", text: /Vu par 1 personne · 2 pas encore/
    assert_select "[data-testid=reader-seen]", text: /Léa/
    assert_select "[data-testid=reader-unseen]", count: 2
    assert_select "[data-testid=reader-unseen]", text: /Abel/
  end

  test "un préchargement Turbo (survol) n'est pas une lecture" do
    en_session_academy!
    connecte @lectrice
    get message_path(@message), headers: { "Sec-Purpose" => "prefetch" }
    assert_response :success
    refute @message.read_by?(@lectrice)
  end

  test "l'API rend les lecteurs sur la lecture d'un message" do
    @message.mark_read!(@lectrice)
    token = ApiToken.create!(user: @admin, hub: @hub, name: "probe-lecteurs", scopes: %w[projecto])
    get "/api/v1/recordings/#{@message.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    readers = response.parsed_body.dig("recording", "readers")
    assert_equal [ @lectrice.id ], readers["seen"].map { |p| p["id"] }
    assert readers["seen"].first["first_seen_at"].present?
    assert_equal [ @absent.id, @admin.id ].sort, readers["not_seen"].map { |p| p["id"] }.sort
  end
end
