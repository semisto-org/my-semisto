require "test_helper"

# #1262 — ISC-1320→1322. LE MARQUEUR « LU » D'UN SALON, ET CE QU'IL COMPTE.
#
# Michael, le 2026-09-16 : « l'important c'est qu'on facilite la transition des
# membres vers Terranova. » Sur Slack, un canal où l'on est passe en gras dès
# qu'une ligne tombe. Ici, une ligne de salon ne prévenait QUE les abonnés du
# salon : un membre du projet non abonné n'avait rien — ni notification, ni
# point, ni compteur — et il n'existait aucun marqueur « lu » fiable par salon
# et par personne (`recording_visits` est purgé à 60 lignes et écrit en
# `rescue`).
#
# Ce banc garde les trois briques du socle : le marqueur (upsert, unicité,
# cascades), le compte par salon en une requête, et la collection de salons qui
# compte pour une personne dans un hub.
class CampfireUnreadTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      Membership.find_or_create_by!(user: u, hub: @ailleurs) { |m| m.role = "member" }
    end
  end

  # ── Le décor ───────────────────────────────────────────────────────────────

  def projet(nom = "Chantier", hub: @hub, membres: [ :moi, :autre ], entre_le: nil)
    p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre)
    { moi: @moi, autre: @autre }.each do |cle, user|
      next unless membres.include?(cle)

      pm = p.project_memberships.create!(user: user)
      pm.update_column(:created_at, entre_le) if entre_le && user == @moi
    end
    p
  end

  def salon(p, nom: "Chat")
    p.install_tool!(kind: "campfire", name: nom, creator: @autre).root_recording.recordable
  end

  def ligne(s, auteur: @autre, corps: "Coucou", le: nil)
    l = s.lines.create!(creator: auteur, body: corps)
    l.update_column(:created_at, le) if le
    l
  end

  # Le compteur de requêtes — même écriture que `ping_unread_counts_test` :
  # Rails 8.1 n'expose pas `assert_queries_count` à l'`ActiveSupport::TestCase`
  # de l'application.
  def compte_requetes
    n = 0
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      n += 1 unless charge[:name] == "SCHEMA" || charge[:sql].to_s.match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)
    end
    yield
    n
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement)
  end

  # ── ISC-1320 — le marqueur ─────────────────────────────────────────────────

  test "le marqueur est UNIQUE par personne et par salon, et il avance" do
    s = salon(projet)

    CampfireRead.touch_read(user: @moi, campfire: s, at: 2.hours.ago)
    assert_equal 1, CampfireRead.where(user: @moi, campfire: s).count

    CampfireRead.touch_read(user: @moi, campfire: s)
    assert_equal 1, CampfireRead.where(user: @moi, campfire: s).count,
      "un second passage doit METTRE À JOUR la ligne, pas en écrire une seconde"
    assert_operator CampfireRead.read_at_for(user: @moi, campfire: s), :>, 1.hour.ago
  end

  test "le marqueur ne RECULE jamais — deux onglets débouncés arrivent dans le désordre" do
    s = salon(projet)
    recent = Time.current

    CampfireRead.touch_read(user: @moi, campfire: s, at: recent)
    CampfireRead.touch_read(user: @moi, campfire: s, at: 3.hours.ago)

    assert_in_delta recent, CampfireRead.read_at_for(user: @moi, campfire: s), 1.second,
      "le PATCH le plus lent écrasait le plus récent, et des lignes déjà lues revenaient"
  end

  test "supprimer le salon emporte ses marqueurs" do
    s = salon(projet)
    CampfireRead.touch_read(user: @moi, campfire: s)

    assert_difference -> { CampfireRead.count }, -1 do
      s.destroy!
    end
  end

  test "supprimer la personne emporte ses marqueurs" do
    s = salon(projet)
    invite = User.create!(full_name: "Passant", email_address: "passant@example.org", password: "secret1234")
    CampfireRead.touch_read(user: invite, campfire: s)

    assert_difference -> { CampfireRead.count }, -1 do
      invite.destroy!
    end
  end

  # ── ISC-1321 — le compte, par salon, en une requête ────────────────────────

  test "compte les lignes des AUTRES postérieures au marqueur" do
    p = projet(entre_le: 3.days.ago)
    s = salon(p)
    CampfireRead.touch_read(user: @moi, campfire: s, at: 1.hour.ago)
    2.times { ligne(s) }

    assert_equal({ s.id => 2 }, Campfire.unread_line_counts_for(@moi, [ s ]))
  end

  test "nos propres lignes ne nous sont jamais nouvelles" do
    p = projet(entre_le: 3.days.ago)
    s = salon(p)
    CampfireRead.touch_read(user: @moi, campfire: s, at: 1.hour.ago)
    ligne(s)
    3.times { ligne(s, auteur: @moi, corps: "c'est moi") }

    assert_equal({ s.id => 1 }, Campfire.unread_line_counts_for(@moi, [ s ]))
  end

  test "les lignes de CHATBOT comptent — c'est du contenu" do
    p = projet(entre_le: 3.days.ago)
    s = salon(p)
    CampfireRead.touch_read(user: @moi, campfire: s, at: 1.hour.ago)
    bot = s.chatbots.create!(name: "Déploiements")
    s.lines.create!(chatbot: bot, body: "Mise en production terminée")

    assert_equal({ s.id => 1 }, Campfire.unread_line_counts_for(@moi, [ s ]),
      "une ligne de chatbot n'a pas de creator_id : `creator_id <> moi` rend NULL en SQL")
  end

  test "un salon lu à l'instant ne figure pas dans le résultat" do
    p = projet(entre_le: 3.days.ago)
    s = salon(p)
    ligne(s)
    CampfireRead.touch_read(user: @moi, campfire: s)

    assert_equal({}, Campfire.unread_line_counts_for(@moi, [ s ]),
      "une clé absente vaut zéro — c'est le contrat que la vue lit avec `.to_i`")
  end

  # LA DÉCISION DE FOND DE L'ISSUE : un salon jamais ouvert compte depuis la date
  # d'ENTRÉE DANS LE PROJET, pas depuis le début des temps.
  test "salon JAMAIS ouvert : on compte depuis l'entrée dans le projet, pas avant" do
    p = projet(entre_le: 2.days.ago)
    s = salon(p)
    3.times { |i| ligne(s, corps: "avant moi #{i}", le: 10.days.ago) }
    2.times { |i| ligne(s, corps: "depuis #{i}", le: 1.hour.ago) }

    assert_equal({ s.id => 2 }, Campfire.unread_line_counts_for(@moi, [ s ]),
      "rejoindre un projet ne doit pas afficher « 412 nouvelles lignes » d'un historique qu'on n'a pas vécu")
  end

  test "sans appartenance au projet, un salon jamais ouvert ne compte rien" do
    p = projet(membres: [ :autre ])
    s = salon(p)
    3.times { ligne(s) }

    assert_equal({}, Campfire.unread_line_counts_for(@moi, [ s ])
      .slice(s.id), "le premier compte commence à la première ouverture, jamais avant")
  end

  test "trois salons, deux marqueurs, une appartenance récente — et UNE seule requête" do
    p = projet(entre_le: 2.days.ago)
    a = salon(p, nom: "Chat A")
    b = salon(p, nom: "Chat B")
    c = salon(p, nom: "Chat C")

    CampfireRead.touch_read(user: @moi, campfire: a, at: 1.hour.ago)
    CampfireRead.touch_read(user: @moi, campfire: b, at: 1.hour.ago)
    2.times { ligne(a) }             # a : 2 depuis le marqueur
    ligne(b, le: 3.hours.ago)        # b : 0 — antérieure au marqueur
    ligne(c, corps: "vieux", le: 5.days.ago) # c : jamais ouvert, ligne AVANT mon entrée
    3.times { ligne(c) }             # c : 3 depuis mon entrée

    comptes = nil
    requetes = compte_requetes { comptes = Campfire.unread_line_counts_for(@moi, [ a, b, c ]) }

    assert_equal({ a.id => 2, c.id => 3 }, comptes)
    assert_equal 1, requetes, "un seul GROUP BY, quel que soit le nombre de salons"
  end

  # ── ISC-1322 — quels salons comptent pour moi ──────────────────────────────

  test "seuls les salons des projets dont je suis MEMBRE comptent" do
    mien = salon(projet("Le mien", entre_le: 2.days.ago))
    autre = salon(projet("Pas le mien", membres: [ :autre ]))

    ids = Campfire.ids_for_member(@moi, @hub)
    assert_includes ids, mien.id
    assert_not_includes ids, autre.id
  end

  test "un Chat ÉTEINT au projet ne compte pas" do
    p = projet(entre_le: 2.days.ago)
    s = salon(p)
    p.tools.find_by(kind: "campfire").update!(enabled: false)

    assert_not_includes Campfire.ids_for_member(@moi, @hub), s.id
  end

  test "un hub qui a éteint le Chat ne compte aucun salon" do
    p = projet(entre_le: 2.days.ago)
    salon(p)
    @hub.update!(disabled_tools: [ "campfire" ])

    assert_empty Campfire.ids_for_member(@moi, @hub),
      "les salons ont quitté les docks — la pastille ne peut pas mener à un écran que le hub ne propose plus"
  end

  test "un projet archivé ou à la corbeille sort du compte" do
    p = projet(entre_le: 2.days.ago)
    s = salon(p)
    assert_includes Campfire.ids_for_member(@moi, @hub), s.id

    p.update!(status: "archived")
    assert_not_includes Campfire.ids_for_member(@moi, @hub), s.id
  end

  test "un salon mis à la CORBEILLE sort du compte" do
    p = projet(entre_le: 2.days.ago)
    s = salon(p)
    s.recording.update!(status: "trashed")

    assert_not_includes Campfire.ids_for_member(@moi, @hub), s.id
  end

  # L'ANTI-FUITE (ISC-195). Un compteur traverse les hubs sans qu'on s'en
  # aperçoive : la mesure n'a pas d'écran pour dire qu'elle s'est trompée
  # d'endroit.
  test "ISC-195 — un salon non lu dans un AUTRE hub n'allume rien ici" do
    p = projet("Là-bas", hub: @ailleurs, entre_le: 2.days.ago)
    s = salon(p)
    2.times { ligne(s) }

    assert_equal 0, Campfire.total_unread_for(@moi, @hub), "la Wallonie compte un non-lu de Catalunya"
    assert_equal 2, Campfire.total_unread_for(@moi, @ailleurs), "prémisse : le non-lu existe bien, ailleurs"
  end

  test "le total du hub est la somme des salons qui comptent pour moi" do
    a = salon(projet("Un", entre_le: 2.days.ago))
    b = salon(projet("Deux", entre_le: 2.days.ago))
    2.times { ligne(a) }
    ligne(b)

    assert_equal 3, Campfire.total_unread_for(@moi, @hub)
  end

  # ── ISC-1325 — la même mesure, rangée par outil ────────────────────────────

  test "le compte par OUTIL rend une entrée par tuile Chat qui a du nouveau" do
    p = projet(entre_le: 2.days.ago)
    s = salon(p)
    2.times { ligne(s) }
    outils = p.tools.includes(:root_recording).to_a
    outil_chat = outils.find { |t| t.kind == "campfire" }

    assert_equal({ outil_chat.id => 2 }, Campfire.unread_counts_by_tool_for(@moi, outils),
      "les outils sans salon, et les salons à zéro, ne portent pas d'entrée")
  end
end
