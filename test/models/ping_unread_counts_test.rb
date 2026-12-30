require "test_helper"

# #1056 (ISC-946) — LE COMPTE DE MESSAGES NON LUS, AGRÉGÉ.
#
# Le jeton de la barre latérale n'avait qu'un booléen (`unread_for?`) et, pour
# seul chiffre, le nombre de participants. Le chiffre qui appelle le clic est
# l'autre : combien de messages nous attendent. Le calculer jeton par jeton
# coûterait deux requêtes par conversation — la rangée en montre jusqu'à vingt.
#
# Ce banc garde les deux propriétés de l'agrégat : ce qu'il compte, et ce qu'il
# coûte.
class PingUnreadCountsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
  end

  def conversation_avec(messages_de_l_autre: 0, messages_de_moi: 0)
    conv = PingConversation.create!(hub: @hub)
    [ @moi, @autre ].each { |u| conv.ping_participants.create!(user: u) }
    messages_de_l_autre.times { |i| conv.ping_messages.create!(creator: @autre, body: "eux #{i}") }
    messages_de_moi.times { |i| conv.ping_messages.create!(creator: @moi, body: "moi #{i}") }
    conv
  end

  # Le compteur de requêtes, écrit ici plutôt qu'emprunté : Rails 8.1 n'expose
  # pas `assert_queries_count` à l'`ActiveSupport::TestCase` de l'application.
  def compte_requetes
    n = 0
    subscription = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      n += 1 unless charge[:name] == "SCHEMA" || charge[:sql].to_s.match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)
    end
    yield
    n
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  test "compte les messages des AUTRES postérieurs à notre seuil de lecture" do
    conv = conversation_avec(messages_de_l_autre: 3)
    assert_equal({ conv.id => 3 }, PingConversation.unread_message_counts_for(@moi, [ conv ]))
  end

  test "nos propres messages ne nous sont pas non lus" do
    conv = conversation_avec(messages_de_l_autre: 1, messages_de_moi: 4)
    assert_equal({ conv.id => 1 }, PingConversation.unread_message_counts_for(@moi, [ conv ]))
  end

  test "une conversation lue ne figure pas dans le résultat" do
    conv = conversation_avec(messages_de_l_autre: 2)
    conv.mark_read_for(@moi)
    assert_equal({}, PingConversation.unread_message_counts_for(@moi, [ conv ]),
      "une clé absente vaut zéro — c'est le contrat que la vue lit avec `.to_i`")
  end

  test "le seuil de lecture est celui de CHAQUE personne, pas un seuil global" do
    conv = conversation_avec(messages_de_l_autre: 2)
    conv.mark_read_for(@moi)
    conv.ping_messages.create!(creator: @moi, body: "je réponds")

    assert_equal({}, PingConversation.unread_message_counts_for(@moi, [ conv ]))
    assert_equal({ conv.id => 1 }, PingConversation.unread_message_counts_for(@autre, [ conv ]),
      "ma réponse est non lue POUR L'AUTRE, et pour personne d'autre")
  end

  test "le résultat porte le même verdict que unread_for?, conversation par conversation" do
    read = conversation_avec(messages_de_l_autre: 1)
    read.mark_read_for(@moi)
    unread = conversation_avec(messages_de_l_autre: 2)

    accounts = PingConversation.unread_message_counts_for(@moi, [ read, unread ])
    [ read, unread ].each do |conv|
      assert_equal conv.unread_for?(@moi), accounts[conv.id].to_i.positive?,
        "le fait et le nombre sortent de la même mesure : ils ne peuvent pas se contredire"
    end
  end

  test "UNE requête, quel que soit le nombre de conversations" do
    convs = 6.times.map { conversation_avec(messages_de_l_autre: 2) }

    one = compte_requetes { PingConversation.unread_message_counts_for(@moi, convs.first(1)) }
    six = compte_requetes { PingConversation.unread_message_counts_for(@moi, convs) }

    assert_equal 1, one
    assert_equal 1, six, "agréger, ne pas boucler (#{one} → #{six})"
  end

  test "sans conversation ni personne, aucune requête n'est émise" do
    conv = conversation_avec(messages_de_l_autre: 1)
    assert_equal 0, compte_requetes { PingConversation.unread_message_counts_for(@moi, []) }
    assert_equal 0, compte_requetes { PingConversation.unread_message_counts_for(nil, [ conv ]) }
  end

  test "une conversation où l'on n'est pas ne rend rien" do
    conv = PingConversation.create!(hub: @hub)
    conv.ping_participants.create!(user: @autre)
    conv.ping_messages.create!(creator: @autre, body: "entre eux")

    assert_equal({}, PingConversation.unread_message_counts_for(@moi, [ conv ]),
      "la jointure passe par NOTRE ligne de participation : sans elle, rien ne remonte")
  end
end
