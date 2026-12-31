require "test_helper"

# #904 — la règle vit AU MODÈLE, pas seulement au contrôleur. L'API privée
# `/api/v1` atteint les mêmes transitions par une autre porte (invariant « pas
# d'architecture parallèle »), et une garde de vue se contourne par un PATCH
# forgé. Ce fichier est la preuve que la protection tient sans contrôleur.
class HqProtectedModelTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @qg = @hub.ensure_hq!(@user)
    @ordinaire = Project.create!(hub: @hub, name: "Verger", kind: "circle",
                                 access: "all_access", creator: @user)
  end

  test "trash! et archive! lèvent sur le QG" do
    assert_raises(Project::HqProtege) { @qg.trash! }
    assert_raises(Project::HqProtege) { @qg.archive! }
    assert_equal "active", @qg.reload.status
  end

  test "trash! et archive! passent sur un projet ordinaire" do
    @ordinaire.archive!
    assert_equal "archived", @ordinaire.reload.status

    @ordinaire.update!(status: "active")
    @ordinaire.trash!
    assert_equal "trashed", @ordinaire.reload.status
    assert_not_nil @ordinaire.trashed_at
  end

  # La garde de méthode ne suffit pas : `projects#update` écrit par `update`, pas
  # par `archive!`. C'est la validation qui ferme les autres portes.
  test "un update direct du statut du QG est refusé par la validation" do
    assert_not @qg.update(status: "archived")
    assert_includes @qg.errors[:status], I18n.t("errors.project.hq_protected")
    assert_equal "active", @qg.reload.status
  end

  test "copier le QG en modèle lève plutôt que de tenter un second QG" do
    assert_raises(Project::HqProtege) do
      Project.create_from_template(@qg, hub: @hub, name: "Copie du QG", creator: @user)
    end
  end

  # ── ensure_hq! ne rend jamais un QG non actif ───────────────────────────
  #
  # Un QG corbeillé AVANT cette passe (les hubs abîmés existent) était retrouvé
  # par `find_or_create_by!(kind: "hq")` et rendu tel quel : le hub restait sans
  # QG vivant. On le restaure plutôt que d'en créer un autre — l'index unique
  # partiel n'est pas scopé sur le statut, un second est donc impossible, et le
  # QG corbeillé porte déjà l'Agenda et le fil du hub.
  test "ensure_hq! restaure un QG corbeillé au lieu de le rendre tel quel" do
    @qg.update_columns(status: "trashed", trashed_at: Time.current)

    render = @hub.ensure_hq!(@user)

    assert_equal @qg.id, render.id, "c'est le MÊME QG — il porte l'Agenda et le fil"
    assert_equal "active", render.status
    assert_nil render.trashed_at
  end

  test "ensure_hq! crée le QG quand le hub n'en a pas" do
    @qg.destroy!
    new = @hub.ensure_hq!(@user)

    assert_equal "hq", new.kind
    assert_equal "active", new.status
    assert_equal "all_access", new.access
  end

  # ── #1138 — le QG naît pointable ────────────────────────────────────────
  #
  # Le QG est le projet où l'on enregistre les heures qui ne visent aucun projet
  # en particulier. Le tiroir de pointage ne propose que les projets dont le
  # drapeau est vrai, et la colonne vaut `false` par défaut : sans ce défaut à la
  # naissance, chaque nouveau hub attend un clic d'admin pour être pointable.
  test "un QG neuf naît avec le suivi du temps activé" do
    @qg.destroy!
    new = @hub.ensure_hq!(@user)

    assert new.time_tracking_enabled?, "le QG naît pointable — sinon le tiroir ne le propose pas"
  end

  # Le défaut vaut à la NAISSANCE seulement : un admin qui a coupé le suivi du
  # temps sur son QG garde sa décision, même si `ensure_hq!` repasse par là.
  test "ensure_hq! ne rallume pas le suivi du temps d'un QG existant qui l'a coupé" do
    @qg.update!(time_tracking_enabled: false)

    render = @hub.ensure_hq!(@user)

    assert_equal @qg.id, render.id
    assert_not render.time_tracking_enabled?, "la décision de l'admin survit à ensure_hq!"
  end

  # Même règle sur la branche « restauration » : on remet le QG debout, on ne
  # rejoue pas ses réglages.
  test "un QG corbeillé restauré garde son suivi du temps coupé" do
    @qg.update!(time_tracking_enabled: false)
    @qg.update_columns(status: "trashed", trashed_at: Time.current)

    render = @hub.ensure_hq!(@user)

    assert_equal "active", render.status
    assert_not render.time_tracking_enabled?
  end
end
