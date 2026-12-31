require "test_helper"

# ── #1098 — LA PORTE D'AMORÇAGE ──────────────────────────────────────────────
#
# `db/seeds.rb` n'est pas un confort de dév : `bin/docker-entrypoint` lance
# `db:prepare` au boot du conteneur Coolify, et `db:prepare` charge les seeds
# quand la base vient d'être créée. Un seed qui lève, c'est un déploiement qui
# ne démarre pas sur une base neuve — et c'est exactement ce qui était vrai sur
# `main` le 2026-09-04 (« Structure doit exister », relevé dans #1098).
#
# La cause n'était pas une validation trop stricte mais un ORDRE : depuis #405,
# `MemberEnrollment` adhère à une STRUCTURE du hub, et `Membership` en crée une
# dès qu'un humain reçoit un accès staff. Le seed créait la première adhésion
# avant la moindre structure. Rien ne le disait, parce que rien ne le testait :
# les fixtures du banc, elles, portent déjà une structure — l'invariant était
# donc satisfait partout SAUF sur une base vierge, le seul endroit sans banc.
#
# Ce fichier ferme ce trou. Il ne teste pas « le seed marche » en général : il
# teste les trois choses qui l'ont cassé et qui le recasseront —
#   1. il aboutit sur une base VIERGE (d'où la troncature) ;
#   2. le rejouer ne duplique ni ne lève ;
#   3. la validation qui l'a fait tomber est toujours là, intacte.
#
# La troncature se fait DANS la transaction du test (PostgreSQL rend `TRUNCATE`
# transactionnel) : les fixtures reviennent au rollback, les tests suivants ne
# voient rien. C'est ce qui permet d'avoir une « base vierge » sans payer un
# chargement de schéma ni un second processus Rails.
class SeedsTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  SEEDS = Rails.root.join("db/seeds.rb")

  # Les tables intouchables : celles que Rails tient pour lui.
  OUTSIDE_TRUNCATION = %w[schema_migrations ar_internal_metadata].freeze

  EXPECTED_TYPES = {
    "Hub" => Hub, "Structure" => Structure, "User" => User, "Membership" => Membership,
    "MemberEnrollment" => MemberEnrollment, "MembershipFeeRate" => MembershipFeeRate,
    "Pole" => Pole, "Project" => Project, "ProjectMembership" => ProjectMembership,
    "Tool" => Tool, "Recording" => Recording, "CampfireLine" => CampfireLine
  }.freeze

  setup do
    Current.reset
    clear_database!
  end

  test "db:seed aboutit sur une base vierge et annonce ce qu'il a créé" do
    output = sow_seeds

    EXPECTED_TYPES.each do |name, klass|
      assert_operator klass.count, :>, 0, "le seed n'a créé aucun #{name}"
      assert_match(/#{name}\s+\d+/, output, "le relevé final ne compte pas les #{name}")
    end

    hub = starting_hub
    assert_equal 1, hub.structures.count, "la structure par défaut manque — c'est elle qui a cassé le seed"
    assert hub.hq_project, "pas de QG (ISC-38)"
  end

  test "l'adhésion créée par le seed est bien rattachée à la structure par défaut du hub" do
    sow_seeds

    hub = starting_hub
    default = hub.structures.find_by(default: true)
    assert default, "le hub n'a pas de structure par défaut"
    assert_equal [ default.id ], hub.member_enrollments.pluck(:structure_id).uniq
  end

  test "rejouer le seed ne lève rien et ne duplique rien" do
    sow_seeds
    first = count

    output = sow_seeds

    assert_equal first, count, "un second passage a modifié les décomptes"
    EXPECTED_TYPES.each_key do |name|
      assert_match(/#{name}\s+\d+\s+\(\+0\)/, output, "le relevé n'annonce pas « +0 » pour les #{name}")
    end
  end

  test "le seed donne de quoi REGARDER un écran : des personnes, un projet outillé, des enregistrements" do
    sow_seeds

    hub = starting_hub
    assert_operator hub.users.where(kind: "human").count, :>=, 2, "un seul humain : rien à regarder"

    circle = hub.projects.find_by(name: "Cercle interne")
    assert circle, "le projet de démarrage manque"
    assert_operator circle.tools.count, :>=, 3, "le projet de démarrage n'est pas outillé"
    assert_operator circle.recordings.where(recordable_type: "Message").count, :>, 0
    assert_operator circle.recordings.where(recordable_type: "Todo").count, :>, 0
    assert_operator CampfireLine.count, :>, 0
  end

  test "le seed n'envoie aucun e-mail — il ne pose jamais Current.user" do
    assert_no_emails { sow_seeds }
    assert_nil Current.user
  end

  # La contrepartie du correctif : on a remis le seed dans l'ordre, on n'a pas
  # desserré la règle. Si quelqu'un « répare » un futur seed en rendant la
  # structure facultative, c'est ici que ça rougit.
  test "la validation tient toujours : pas d'adhésion sans structure" do
    sow_seeds

    # Un hub tout neuf, sans structure : exactement l'état dans lequel le seed
    # cassé créait sa première adhésion.
    new = Hub.create!(name: "Hub sans structure")
    assert_empty new.structures

    membership = MemberEnrollment.new(member: Member.first, hub: new)

    assert_not membership.valid?
    assert_includes membership.errors.attribute_names, :structure
  end

  private

  def sow_seeds = capture_io { load SEEDS }.first

  # Le hub que le seed compose pour DÉMARRER : le seul.
  def starting_hub = Hub.sole

  def count = EXPECTED_TYPES.transform_values(&:count)

  # Une base vierge, obtenue dans la transaction du test : `TRUNCATE` est
  # transactionnel sous PostgreSQL, `CASCADE` règle l'ordre des clés étrangères,
  # et le rollback de fin de test rend les fixtures au banc.
  def clear_database!
    connection = ActiveRecord::Base.connection
    tables = (connection.tables - OUTSIDE_TRUNCATION).map { |t| connection.quote_table_name(t) }
    connection.execute("TRUNCATE #{tables.join(', ')} CASCADE")
  end
end
