require "test_helper"

# ISC-1110 — UN RECORDING NE DEVIENT JAMAIS SON PROPRE DESCENDANT.
#
# La garde est sur la SPINE et non dans l'écran qui n'offre pas la cible :
# masquer une destination de dépôt n'est pas une frontière. `vault_items#bulk`
# ne refusait que le cas dégénéré « A dans A » ; « ranger A dans A/B » aurait
# détaché la branche de l'arbre — plus aucune racine n'y menant, plus aucun
# écran ne la montrant, et la corbeille elle-même ne la retrouvant pas.
#
# Écrite ici, elle vaut pour TOUS les chemins d'écriture — web, API, lot,
# glisser, et ceux qui n'existent pas encore.
class RecordingParentCycleTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @a = dossier!("A", sous: @vault)
    @b = dossier!("A/B", sous: @a)
    @c = dossier!("A/B/C", sous: @b)
  end

  test "un dossier ne devient pas son propre parent" do
    assert_not @a.update(parent: @a)
    assert_equal @vault, @a.reload.parent
  end

  test "un dossier ne descend pas sous son enfant" do
    assert_not @a.update(parent: @b), "A rangé dans A/B détacherait la branche"
    assert_equal @vault, @a.reload.parent
    assert_equal @a, @b.reload.parent
  end

  test "un dossier ne descend pas sous son petit-enfant" do
    assert_not @a.update(parent: @c)
    assert_equal @vault, @a.reload.parent
  end

  # Le refus est SILENCIEUX au sens de l'écran (rien ne bouge, pas de page
  # d'erreur), mais il est NOMMÉ au modèle : sans erreur portée sur `parent`,
  # un appelant qui lit `errors` ne saurait pas ce qu'on lui a refusé.
  test "le refus se dit sur l'attribut parent" do
    @a.parent = @b
    assert_not @a.valid?
    assert_includes @a.errors.attribute_names, :parent
  end

  # Ce qui doit continuer de passer — la garde ne coûte rien aux déplacements
  # légitimes, dans les deux sens de l'arbre.
  test "descendre un élément dans un dossier reste possible" do
    doc = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                             recordable: Document.new, title: "Devis")

    assert doc.update(parent: @c)
    assert_equal @c, doc.reload.parent
  end

  test "remonter un dossier d'un niveau reste possible" do
    assert @c.update(parent: @vault), "C remonte à la racine du coffre"
    assert_equal @vault, @c.reload.parent
  end

  test "déplacer un dossier sous un frère reste possible" do
    d = dossier!("D", sous: @vault)

    assert d.update(parent: @b)
    assert_equal @b, d.reload.parent
  end

  # La remontée est bornée par les nœuds déjà vus : un cycle déjà présent en
  # base (donnée héritée, écriture brute) ne doit pas faire tourner la
  # validation indéfiniment — elle refuse, elle ne pend pas.
  test "un cycle déjà en base ne fait pas tourner la garde à l'infini" do
    # Posé SANS validation, exprès : c'est l'état qu'on veut survivre.
    Recording.where(id: @a.id).update_all(parent_id: @c.id)
    autre = dossier!("E", sous: @vault)

    assert_nothing_raised do
      Timeout.timeout(5) { autre.update(parent: @b) }
    end
  end

  private
    def dossier!(titre, sous:)
      Recording.compose!(bucket: @project, creator: @user, parent: sous, recordable: Vault.new, title: titre)
    end
end
