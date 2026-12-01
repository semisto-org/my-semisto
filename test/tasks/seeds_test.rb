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
  HORS_TRONCATURE = %w[schema_migrations ar_internal_metadata].freeze

  TYPES_ATTENDUS = {
    "Hub" => Hub, "Structure" => Structure, "User" => User, "Membership" => Membership,
    "MemberEnrollment" => MemberEnrollment, "MembershipFeeRate" => MembershipFeeRate,
    "Pole" => Pole, "Project" => Project, "ProjectMembership" => ProjectMembership,
    "Tool" => Tool, "Recording" => Recording, "CampfireLine" => CampfireLine
  }.freeze

  setup do
    Current.reset
    vider_la_base!
  end

  test "db:seed aboutit sur une base vierge et annonce ce qu'il a créé" do
    sortie = semer

    TYPES_ATTENDUS.each do |nom, klass|
      assert_operator klass.count, :>, 0, "le seed n'a créé aucun #{nom}"
      assert_match(/#{nom}\s+\d+/, sortie, "le relevé final ne compte pas les #{nom}")
    end

    hub = hub_de_demarrage
    assert_equal 1, hub.structures.count, "la structure par défaut manque — c'est elle qui a cassé le seed"
    assert hub.hq_project, "pas de QG (ISC-38)"

    # ISC-1130 — le seed pose AUSSI le hub produit et son projet singleton : une
    # base fraîche doit pouvoir ouvrir /builder sans commande à la main.
    assert Hub.find_by(slug: Hub::PRODUCT_SLUG), "le hub produit manque"
    assert Project.find_by(kind: "builder"), "le projet Terranova Builder manque"
  end

  test "l'adhésion créée par le seed est bien rattachée à la structure par défaut du hub" do
    semer

    hub = hub_de_demarrage
    defaut = hub.structures.find_by(default: true)
    assert defaut, "le hub n'a pas de structure par défaut"
    assert_equal [ defaut.id ], hub.member_enrollments.pluck(:structure_id).uniq
  end

  test "rejouer le seed ne lève rien et ne duplique rien" do
    semer
    premiers = decompte

    sortie = semer

    assert_equal premiers, decompte, "un second passage a modifié les décomptes"
    TYPES_ATTENDUS.each_key do |nom|
      assert_match(/#{nom}\s+\d+\s+\(\+0\)/, sortie, "le relevé n'annonce pas « +0 » pour les #{nom}")
    end
  end

  test "le seed donne de quoi REGARDER un écran : des personnes, un projet outillé, des enregistrements" do
    semer

    hub = hub_de_demarrage
    assert_operator hub.users.where(kind: "human").count, :>=, 2, "un seul humain : rien à regarder"

    cercle = hub.projects.find_by(name: "Cercle interne")
    assert cercle, "le projet de démarrage manque"
    assert_operator cercle.tools.count, :>=, 3, "le projet de démarrage n'est pas outillé"
    assert_operator cercle.recordings.where(recordable_type: "Message").count, :>, 0
    assert_operator cercle.recordings.where(recordable_type: "Todo").count, :>, 0
    assert_operator CampfireLine.count, :>, 0
  end

  test "le seed n'envoie aucun e-mail — il ne pose jamais Current.user" do
    assert_no_emails { semer }
    assert_nil Current.user
  end

  # La contrepartie du correctif : on a remis le seed dans l'ordre, on n'a pas
  # desserré la règle. Si quelqu'un « répare » un futur seed en rendant la
  # structure facultative, c'est ici que ça rougit.
  test "la validation tient toujours : pas d'adhésion sans structure" do
    semer

    # Un hub tout neuf, sans structure : exactement l'état dans lequel le seed
    # cassé créait sa première adhésion.
    neuf = Hub.create!(name: "Hub sans structure")
    assert_empty neuf.structures

    adhesion = MemberEnrollment.new(member: Member.first, hub: neuf)

    assert_not adhesion.valid?
    assert_includes adhesion.errors.attribute_names, :structure
  end

  private

  def semer = capture_io { load SEEDS }.first

  # Le hub que le seed compose pour DÉMARRER — distinct du hub produit
  # « terranova », qui ne porte que le Terranova Builder (ISC-1130) et n'a ni
  # collectif ni écran à regarder.
  def hub_de_demarrage = Hub.where.not(slug: Hub::PRODUCT_SLUG).sole

  def decompte = TYPES_ATTENDUS.transform_values(&:count)

  # Une base vierge, obtenue dans la transaction du test : `TRUNCATE` est
  # transactionnel sous PostgreSQL, `CASCADE` règle l'ordre des clés étrangères,
  # et le rollback de fin de test rend les fixtures au banc.
  def vider_la_base!
    connexion = ActiveRecord::Base.connection
    tables = (connexion.tables - HORS_TRONCATURE).map { |t| connexion.quote_table_name(t) }
    connexion.execute("TRUNCATE #{tables.join(', ')} CASCADE")
  end
end
