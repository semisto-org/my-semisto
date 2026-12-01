require "test_helper"

# ISC-1130/1131/1132 (#1181) — le socle du Terranova Builder, au modèle.
#
# Ce que ce banc prouve, et pourquoi il vaut la peine : une demande est un
# RECORDABLE, donc tout ce qui fait la vie d'un élément chez nous (commenter,
# booster, mettre en favori, jeter, retrouver par la recherche) doit marcher
# SANS qu'on l'ait écrit. Un test qui le vérifie n'est pas un test redondant :
# c'est la preuve qu'aucune architecture parallèle n'a été posée à côté.
class BuilderRequestTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @projet = Project.builder
  end

  # ── Le hub produit ─────────────────────────────────────────────────────────

  test "Hub.product! est idempotent : deux appels, un hub" do
    premier = Hub.product!
    assert_equal "terranova", premier.slug
    assert_equal "fr", premier.default_locale
    assert_equal "Europe/Brussels", premier.timezone

    assert_no_difference -> { Hub.count } do
      assert_equal premier.id, Hub.product!.id
    end
  end

  test "le hub produit n'apparaît pas dans le sélecteur d'un utilisateur wallon" do
    Hub.product!
    wallon = users(:two)

    assert_not_includes wallon.hubs.map(&:slug), "terranova",
      "le hub produit ne se voit QUE de ses membres — l'absence de Membership suffit"
  end

  test "Nova porte le grant builder, global et idempotent" do
    Hub.product!
    Hub.product!

    assert User.nova.builder?
    assert_equal 1, InterfaceGrant.where(user: User.nova, interface: "builder").count
    assert_nil InterfaceGrant.find_by(user: User.nova, interface: "builder").hub_id
  end

  # ── Le projet singleton ────────────────────────────────────────────────────

  test "Project.builder est un singleton global, gardé par la validation ET par l'index" do
    premier = Project.builder
    assert_equal "Terranova Builder", premier.name
    assert_equal "all_access", premier.access
    assert_empty premier.tools, "le projet builder naît SANS outil : sa lentille est son écran"
    assert_equal premier.id, Project.builder.id

    second = Hub.product!.projects.new(kind: "builder", name: "Bis", creator: @user)
    assert_not second.valid?
    assert_includes second.errors[:kind].join, "un seul projet Terranova Builder"

    # Et la DB refuse même en sautant les validations : l'index partiel unique.
    assert_raises(ActiveRecord::RecordNotUnique) do
      second.save!(validate: false)
    end
  end

  test "builder n'est pas créable : il est hors de CREATABLE_KINDS" do
    assert_includes Project::KINDS, "builder"
    assert_not_includes Project::CREATABLE_KINDS, "builder"
  end

  test "le projet builder ne s'archive ni ne se jette" do
    projet = Project.builder

    assert_raises(Project::BuilderProtege) { projet.archive! }
    assert_raises(Project::BuilderProtege) { projet.trash! }
    # Et par la porte des attributs, que l'API et la console empruntent.
    assert_not projet.update(status: "archived")
    assert_equal "active", projet.reload.status
  end

  # ── Le recordable ──────────────────────────────────────────────────────────

  test "BuilderRequest est au registre des recordables" do
    assert_includes Recording::RECORDABLE_TYPES, "BuilderRequest"
  end

  test "le titre vit sur le Recording : présent et borné" do
    sans_titre = Recording.new(bucket: @projet, creator: @user, recordable: BuilderRequest.new(kind: "bug"))
    assert_not sans_titre.valid?
    assert_includes sans_titre.errors.attribute_names, :title

    trop_long = Recording.new(bucket: @projet, creator: @user, title: "x" * 141,
                              recordable: BuilderRequest.new(kind: "bug"))
    assert_not trop_long.valid?
  end

  test "kind et status sont bornés, le statut naît à Nouveau" do
    demande = composer!
    assert_equal "new", demande.recordable.status

    assert_not BuilderRequest.new(kind: "wat").valid?
    mauvais = BuilderRequest.new(kind: "bug", status: "wat")
    assert_not mauvais.valid?
  end

  test "declined_reason est exigé si et seulement si le statut est refusé" do
    demande = composer!.recordable

    demande.status = "declined"
    assert_not demande.valid?, "un refus SANS raison n'est pas un refus"

    # ISC-1156 (#1184) — la raison doit aussi être ASSEZ LONGUE : sous vingt
    # caractères on n'écrit pas une raison, on écrit une humeur. « Hors
    # périmètre. » passait ici avant B4 ; il ne passe plus, et c'est le but.
    demande.declined_reason = "Hors périmètre."
    assert_not demande.valid?

    demande.declined_reason = "Hors périmètre : ça relève de l'ancienne application."
    assert demande.valid?

    demande.status = "new"
    assert_not demande.valid?, "une raison de refus sur une demande non refusée ne veut rien dire"
  end

  test "une demande ne se fusionne pas dans elle-même" do
    une = composer!.recordable
    autre = composer!(titre: "Autre").recordable

    une.merged_into = une
    assert_not une.valid?

    une.merged_into = autre
    assert une.valid?
  end

  # ── Ce qui est HÉRITÉ, et qu'on prouve ─────────────────────────────────────

  test "le créateur est abonné et la naissance entre dans l'activité" do
    demande = composer!
    demande.subscribe!(@user)
    demande.record_event!(actor: @user, action: "created")

    assert demande.subscribed?(@user)
    assert demande.events.exists?(action: "created")
  end

  test "commenter, booster, mettre en favori, jeter et restaurer : tout est hérité" do
    demande = composer!

    commentaire = demande.comment!(creator: @user, body: "<div>Moi aussi</div>")
    assert_equal "Comment", commentaire.recordable_type
    assert_equal 1, demande.comments.count

    demande.boost!(booster: @user, content: "🙌")
    assert_equal 1, demande.boosts.count

    demande.toggle_bookmark!(@user)
    assert demande.bookmarked?(@user)

    demande.trash!
    assert_equal "trashed", demande.reload.status
    demande.restore!
    assert_equal "active", demande.reload.status
  end

  test "la recherche de la spine la trouve par son titre ET par son corps" do
    demande = composer!(titre: "Le calendrier déborde")
    demande.recordable.update!(body: "<div>Une bricole inattendue sur mobile</div>")

    assert_includes Recording.search("calendrier").pluck(:id), demande.id
    assert_includes Recording.search("bricole").pluck(:id), demande.id
  end

  # ── L'écriture : qui peut, qui ne peut plus ────────────────────────────────

  test "editable_by? — l'auteur tant que c'est Nouveau, un bâtisseur toujours, un tiers jamais" do
    demande = composer!
    requete = demande.recordable
    tiers = users(:two)

    assert requete.editable_by?(@user), "l'auteur édite tant que la demande est Nouveau"
    assert_not requete.editable_by?(tiers)
    assert_not requete.editable_by?(nil), "un visiteur non connecté n'écrit rien"

    # Passé « Nouveau », la demande a été lue et triée : l'auteur ne la réécrit
    # plus — ce serait changer ce sur quoi les autres se sont prononcés.
    requete.update!(status: "considering")
    assert_not requete.editable_by?(@user)

    # Un bâtisseur, lui, corrige tout, quel que soit le statut.
    grant!(tiers, "builder", hub: hubs(:wallonie))
    assert requete.editable_by?(tiers.reload)
  end

  test "update_by! refuse par une exception, et écrit le titre sur le Recording" do
    demande = composer!
    requete = demande.recordable

    assert_raises(BuilderRequest::NotEditable) do
      requete.update_by!(users(:two), title: "Détourné")
    end

    requete.update_by!(@user, title: "Titre corrigé", body: "<div>mieux</div>")
    assert_equal "Titre corrigé", demande.reload.title
    assert_includes requete.reload.body.to_s, "mieux"
  end

  test "le contexte de capture est un constat : il ne se retouche pas" do
    neuve = BuilderRequest.new(kind: "bug", page_url: "https://app.semisto.org/projects/1",
                               viewport: "390x844")
    Recording.compose!(bucket: @projet, creator: @user, recordable: neuve, title: "Avec contexte")

    # `attr_readonly` : Rails REFUSE l'écriture plutôt que de l'ignorer en
    # silence — un constat qu'on peut retoucher n'est plus un constat, et un
    # refus muet ferait croire à l'appelant qu'il a réussi.
    assert_raises(ActiveRecord::ReadonlyAttributeError) do
      neuve.update!(page_url: "https://ailleurs.test")
    end
    assert_equal "https://app.semisto.org/projects/1", neuve.reload.page_url
    assert_equal "390x844", neuve.viewport
  end

  private

  def composer!(titre: "Le bouton ne répond pas", kind: "bug")
    Recording.compose!(bucket: @projet, creator: @user,
                       recordable: BuilderRequest.new(kind: kind), title: titre)
  end
end
