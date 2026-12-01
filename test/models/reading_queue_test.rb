require "test_helper"

# #1263 — ISC-1329→1331. LA FILE « À LIRE », MESURÉE À LA SOURCE.
#
# Ce que ce banc garde, c'est le COÛT et la COMPOSITION : la file ne mesure rien
# de neuf (elle tient exactement les agrégats dont `UnreadTally` prend la
# somme), ses extraits viennent d'une requête par famille, et ses lignes ne se
# calculent que si on les demande.
class ReadingQueueTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    Current.user = @moi
    Current.hub = @hub
  end

  teardown { Current.reset }

  def projet(nom = "Chantier", entre_le: 3.days.ago)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @autre)
    p.project_memberships.create!(user: @autre)
    p.project_memberships.create!(user: @moi).update_column(:created_at, entre_le)
    p
  end

  # Membre du projet, PAS abonné au salon — le décor de #1262 : c'est
  # précisément la personne qui n'avait aucun signal avant cette famille
  # d'issues.
  def salon(p, nom: "Chat")
    outil = p.install_tool!(kind: "campfire", name: nom, creator: @autre)
    outil.update!(settings: { "auto_subscribe" => false })
    outil.root_recording.subscriptions.destroy_all
    outil.root_recording
  end

  def ligne(recording, corps: "Coucou", auteur: @autre, le: nil)
    l = recording.recordable.lines.create!(creator: auteur, body: corps)
    l.update_column(:created_at, le) if le
    l
  end

  def conversation(nom: nil, avec: nil)
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, avec || @autre ])
    conv.update!(name: nom) if nom
    conv
  end

  def poster(conv, corps: "Tu as vu ?", auteur: @autre, le: nil)
    m = conv.ping_messages.create!(creator: auteur, body: corps)
    m.update_column(:created_at, le) if le
    m
  end

  # Le compteur de requêtes — même écriture que `campfire_unread_test`.
  def compte_requetes(motif: nil)
    n = 0
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      next if charge[:name] == "SCHEMA"
      next if charge[:sql].to_s.match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)
      next if motif && !charge[:sql].to_s.match?(motif)

      n += 1
    end
    yield
    n
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement)
  end

  # ── ISC-1331 — le coût ─────────────────────────────────────────────────────

  test "sans rien à lire, la file ne coûte que ses agrégats et ne rend aucune ligne" do
    file = nil
    requetes = compte_requetes { file = ReadingQueue.for(@moi, @hub) }

    assert_not file.any?
    assert_equal 0, file.count
    # Deux agrégats de non-lu (pings, salons) plus la liste de mes conversations
    # que le premier doit borner : c'est EXACTEMENT ce que `UnreadTally` payait
    # déjà avant cette issue, pas une requête de plus.
    assert_operator requetes, :<=, 4, "la file ne doit rien coûter de plus que le compteur"

    # Et les LIGNES ne se calculent pas : il n'y a rien à montrer.
    assert_equal 0, compte_requetes { file.pings + file.chats }
  end

  test "la file tient exactement les nombres de UnreadTally" do
    2.times { poster(conversation) }
    chat = salon(projet)
    3.times { |i| ligne(chat, corps: "l#{i}") }

    file = ReadingQueue.for(@moi, @hub)
    reference = UnreadTally.for(@moi, @hub)

    assert_equal reference.pings, file.tally.pings
    assert_equal reference.chats, file.tally.chats
    assert_equal reference.notifications, file.tally.notifications
    assert_equal 2, file.tally.pings
    assert_equal 3, file.tally.chats
  end

  # ── ISC-1329 — les pings ───────────────────────────────────────────────────

  test "une ligne par conversation à lire, la plus récente en tête, extrait du dernier message" do
    vieille = conversation(nom: "Devis serre")
    poster(vieille, corps: "Le premier", le: 3.hours.ago)
    poster(vieille, corps: "Le dernier de la vieille", le: 2.hours.ago)
    # Une seconde conversation DISTINCTE : un groupe nommé, pour ne pas retomber
    # sur la même paire de participants — `one_on_one` est idempotent par
    # ensemble de personnes, et rendrait la première.
    fraiche = PingConversation.create!(hub: @hub, name: "Livraison plants")
    [ @moi, @autre ].each { |u| fraiche.ping_participants.create!(user: u) }
    poster(fraiche, corps: "Elle arrive demain", le: 10.minutes.ago)

    file = ReadingQueue.for(@moi, @hub)

    assert_equal [ fraiche.id, vieille.id ], file.pings.map { |l| l.conversation.id },
      "le tri se fait sur le DERNIER message, pas sur la création"
    assert_equal "Elle arrive demain", file.pings.first.excerpt
    assert_equal "Le dernier de la vieille", file.pings.last.excerpt
    assert_equal @autre, file.pings.first.author
    assert_equal 1, file.pings.first.count
  end

  test "nos propres messages ne nous attendent pas" do
    conv = conversation
    poster(conv, corps: "C'est moi qui parle", auteur: @moi)

    assert_not ReadingQueue.for(@moi, @hub).any?
  end

  test "huit lignes au plus, et le reste se dit en une phrase" do
    10.times do |i|
      conv = PingConversation.create!(hub: @hub, name: "Groupe #{i}")
      [ @moi, @autre ].each { |u| conv.ping_participants.create!(user: u) }
      poster(conv, corps: "Message #{i}", le: i.minutes.ago)
    end

    file = ReadingQueue.for(@moi, @hub)
    assert_equal 8, file.pings.size
    assert_equal 2, file.pings_extra
    assert_equal 10, file.count
  end

  test "le texte d'une pièce jointe ne fuit jamais dans l'extrait" do
    conv = conversation
    m = conv.ping_messages.new(creator: @autre)
    m.files.attach(io: StringIO.new("secret du fichier"), filename: "notes.txt", content_type: "text/plain")
    m.save!

    assert_nil ReadingQueue.for(@moi, @hub).pings.first.excerpt,
      "sans texte, la file n'a rien à montrer — la vue écrit « a partagé un fichier »"
  end

  # ── ISC-1330 — les salons ──────────────────────────────────────────────────

  test "les extraits de DIX salons à lire viennent d'UNE requête sur campfire_lines" do
    salons = 10.times.map { |i| salon(projet("Chantier #{i}"), nom: "Chat") }
    salons.each_with_index { |s, i| ligne(s, corps: "Ligne du salon #{i}", le: i.minutes.ago) }

    file = ReadingQueue.for(@moi, @hub)
    requetes = compte_requetes(motif: /FROM "campfire_lines"/) { file.chats }

    assert_equal 8, file.chats.size
    assert_equal 2, file.chats_extra
    assert_equal 1, requetes,
      "la dernière ligne de chaque salon sort d'un seul DISTINCT ON, jamais d'une requête par ligne"
  end

  test "une ligne de salon porte son projet, son recording et son compte" do
    p = projet("Verger nord")
    chat = salon(p)
    ligne(chat, corps: "On plante lundi")
    ligne(chat, corps: "Apporte la bêche")

    row = ReadingQueue.for(@moi, @hub).chats.sole
    assert_equal p, row.project
    assert_equal chat, row.recording
    assert_equal 2, row.count
    assert_equal "Apporte la bêche", row.excerpt
    assert_equal @autre, row.author
  end

  # ── ISC-1331 — aucun N+1 sur seize lignes ──────────────────────────────────

  test "huit pings et huit salons ne font pas grimper les requêtes avec le nombre de lignes" do
    8.times do |i|
      conv = PingConversation.create!(hub: @hub, name: "Groupe #{i}")
      [ @moi, @autre ].each { |u| conv.ping_participants.create!(user: u) }
      poster(conv, corps: "Message #{i}", le: i.minutes.ago)
    end
    8.times { |i| ligne(salon(projet("Chantier #{i}")), corps: "Ligne #{i}") }

    file = ReadingQueue.for(@moi, @hub)
    requetes = compte_requetes { file.pings && file.chats }

    assert_equal 8, file.pings.size
    assert_equal 8, file.chats.size
    # Deux DISTINCT ON, deux chargements de collection, et leurs préchargements
    # — un plafond, pas un compte exact : il rougit sur un N+1 (qui ferait
    # dépasser vingt), pas sur un `includes` de plus.
    assert_operator requetes, :<=, 20, "seize lignes ne doivent pas coûter seize requêtes de plus"
  end

  # ── ISC-195 — pas de fuite entre hubs ──────────────────────────────────────

  test "un ping d'un autre hub n'entre pas dans la file de celui-ci" do
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: autre_hub) { |m| m.role = "member" }
    Membership.find_or_create_by!(user: @autre, hub: autre_hub) { |m| m.role = "member" }
    ailleurs = PingConversation.create!(hub: autre_hub, name: "Là-bas")
    [ @moi, @autre ].each { |u| ailleurs.ping_participants.create!(user: u) }
    poster(ailleurs, corps: "Hola")

    assert_not ReadingQueue.for(@moi, @hub).any?
    assert ReadingQueue.for(@moi, autre_hub).any?
  end
end
