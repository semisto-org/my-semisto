require "test_helper"

# ISC-1147/1150/1151/1152 (#1183) — LES GESTES DE TRIAGE, AU MODÈLE.
#
# Ce banc ne passe par AUCUN contrôleur : tout ce qu'il prouve est vrai de
# l'écran, de l'API et de la console, parce que les trois franchissent la même
# porte. Une garde qui ne tiendrait que côté web serait une garde contournable
# par un jeton — c'est la règle spine #876, et c'est ce qui se mesure ici.
class BuilderTriageTest < ActiveSupport::TestCase
  setup do
    @projet = Project.builder
    @auteur = users(:one)
    @autre = users(:two)
    @batisseur = User.create!(email_address: "batisseur-triage@example.com", password: "password",
                              first_name: "Bea", last_name: "Bâtisseuse")
    Membership.create!(user: @batisseur, hub: hubs(:wallonie), role: "member")
    InterfaceGrant.create!(user: @batisseur, interface: "builder", hub: nil)
  end

  # ── ISC-1147 — « Moi aussi » ───────────────────────────────────────────────

  test "voter crée UNE voix, abonne, et reste idempotent" do
    demande = composer!(creator: @auteur)

    assert_difference -> { BuilderVote.count }, 1 do
      demande.recordable.vote!(@autre)
    end
    assert demande.subscribed?(@autre), "la voix ABONNE — c'est ainsi qu'on tient les gens au courant sans effort"
    assert_equal 1, demande.recordable.reload.votes_count

    # Second appel : ni exception, ni doublon. Un double-clic ne doit pas être
    # une erreur à l'écran.
    assert_no_difference -> { BuilderVote.count } do
      demande.recordable.vote!(@autre)
    end
    assert_equal 1, demande.recordable.reload.votes_count
  end

  test "l'unicité tient au niveau de la table, pas seulement du geste" do
    demande = composer!(creator: @auteur)
    BuilderVote.create!(builder_request: demande.recordable, user: @autre)

    double = BuilderVote.new(builder_request: demande.recordable, user: @autre)
    assert_not double.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { double.save!(validate: false) }
  end

  test "le créateur ne vote pas sa propre demande" do
    demande = composer!(creator: @auteur)

    assert_raises(BuilderRequest::OwnRequest) { demande.recordable.vote!(@auteur) }
    assert_equal 0, demande.recordable.reload.votes_count
  end

  test "retirer sa voix GARDE l'abonnement" do
    demande = composer!(creator: @auteur)
    demande.recordable.vote!(@autre)

    assert demande.recordable.unvote!(@autre)
    assert_equal 0, demande.recordable.reload.votes_count
    assert demande.subscribed?(@autre),
      "la personne a peut-être commenté : la déshabiter du fil serait une décision qu'elle n'a pas prise"
  end

  test "une voix ne notifie personne et ne journalise rien — le silence est voulu (D3)" do
    demande = composer!(creator: @auteur)
    demande.subscribe!(@auteur)

    assert_no_difference [ -> { Notification.count }, -> { Event.where(target: demande).count } ] do
      demande.recordable.vote!(@autre)
    end
  end

  # ── ISC-1150 — Les étiquettes ──────────────────────────────────────────────

  test "étiqueter crée le tag à la volée dans le hub produit, et journalise" do
    demande = composer!(creator: @auteur)

    assert_difference -> { Tag.count }, 2 do
      demande.recordable.tag!([ "Mobile", "calendrier" ], by: @batisseur)
    end
    assert_equal %w[Mobile calendrier].sort, demande.recordable.reload.tags.map(&:name).sort
    assert_equal Hub.product!.id, Tag.find_by(name: "Mobile").hub_id,
      "le vocabulaire du Builder vit dans le hub produit, jamais dans celui du hub courant"

    event = demande.events.find_by(action: "builder.tagged")
    assert event, "poser une étiquette est une décision : elle se lit dans l'activité"
    assert_equal %w[Mobile calendrier].sort, event.details["tags"].sort
  end

  test "la casse ne crée pas un second tag" do
    demande = composer!(creator: @auteur)
    autre = composer!(creator: @auteur, titre: "Une autre")
    demande.recordable.tag!("Mobile", by: @batisseur)

    assert_no_difference -> { Tag.count } do
      autre.recordable.tag!("MOBILE", by: @batisseur)
    end
    assert_equal [ "Mobile" ], autre.recordable.reload.tags.map(&:name)
  end

  test "étiqueter demande le grant, et le refus vient du modèle" do
    demande = composer!(creator: @auteur)

    assert_raises(BuilderRequest::NotABuilder) { demande.recordable.tag!("mobile", by: @autre) }
    assert_raises(BuilderRequest::NotABuilder) { demande.recordable.untag!("mobile", by: @autre) }
    assert_empty demande.recordable.reload.tags
  end

  test "retirer une étiquette la détache et le journalise" do
    demande = composer!(creator: @auteur)
    demande.recordable.tag!("mobile", by: @batisseur)

    assert_equal [ "mobile" ], demande.recordable.untag!("MOBILE", by: @batisseur)
    assert_empty demande.recordable.reload.tags
    assert demande.events.exists?(action: "builder.untagged")
  end

  test "supprimer un tag du hub DÉTACHE, il ne touche pas aux demandes" do
    demande = composer!(creator: @auteur)
    demande.recordable.tag!("mobile", by: @batisseur)
    tag = Tag.find_by(name: "mobile")

    assert_difference -> { BuilderRequestTag.count }, -1 do
      tag.destroy!
    end
    assert demande.reload.persisted?, "la demande ne bouge pas d'un iota"
    assert_empty demande.recordable.reload.tags
  end

  # ── ISC-1151 — La fusion ───────────────────────────────────────────────────

  test "les quatre refus de la fusion, nommés" do
    doublon = composer!(creator: @auteur, titre: "La doublon")
    maitresse = composer!(creator: @autre, titre: "La maîtresse")

    assert_raises(BuilderRequest::NotABuilder) { doublon.recordable.merge_into!(maitresse.recordable, by: @autre) }

    erreur = assert_raises(BuilderRequest::CannotMerge) do
      doublon.recordable.merge_into!(doublon.recordable, by: @batisseur)
    end
    assert_equal "self_merge", erreur.message

    maitresse.recordable.update!(status: "declined", declined_reason: "Hors périmètre, on en reparle plus tard.")
    erreur = assert_raises(BuilderRequest::CannotMerge) do
      doublon.recordable.merge_into!(maitresse.recordable, by: @batisseur)
    end
    assert_equal "master_closed", erreur.message

    maitresse.recordable.update!(status: "new", declined_reason: nil)
    doublon.recordable.update!(status: "merged", merged_into: maitresse.recordable)
    erreur = assert_raises(BuilderRequest::CannotMerge) do
      doublon.recordable.merge_into!(maitresse.recordable, by: @batisseur)
    end
    assert_equal "already_merged", erreur.message
  end

  test "fusionner : les voix et les abonnements rejoignent la maîtresse, sans doublon" do
    doublon = composer!(creator: @auteur, titre: "La doublon")
    maitresse = composer!(creator: @autre, titre: "La maîtresse")
    commun = User.create!(email_address: "commun@example.com", password: "password", first_name: "Commun")
    seul = User.create!(email_address: "seul@example.com", password: "password", first_name: "Seul")

    doublon.recordable.vote!(commun)
    doublon.recordable.vote!(seul)
    maitresse.recordable.vote!(commun)

    doublon.recordable.merge_into!(maitresse.recordable, by: @batisseur)

    votants = maitresse.recordable.reload.voters.map(&:id)
    assert_includes votants, commun.id
    assert_includes votants, seul.id
    assert_includes votants, @auteur.id, "le créateur de la doublon devient votant de la maîtresse"
    assert_not_includes votants, @autre.id, "on ne vote pas pour soi : l'auteur de la maîtresse reste dehors"
    assert_equal votants.uniq.size, votants.size, "un votant des deux compte une fois"

    assert_equal votants.size, maitresse.recordable.votes_count, "le compteur suit l'union"
    assert_equal 0, doublon.recordable.reload.votes_count, "la doublon n'a plus de voix : elles sont parties"

    assert maitresse.subscribed?(commun)
    assert maitresse.subscribed?(seul)
    assert maitresse.subscribed?(@auteur)
  end

  test "fusionner : statut, lien, deux commentaires, deux événements, une notification" do
    doublon = composer!(creator: @auteur, titre: "La doublon")
    maitresse = composer!(creator: @autre, titre: "La maîtresse")
    suiveur = User.create!(email_address: "suiveur@example.com", password: "password", first_name: "Suiveur")
    doublon.recordable.vote!(suiveur)

    doublon.recordable.merge_into!(maitresse.recordable, by: @batisseur)

    assert_equal "merged", doublon.recordable.reload.status
    assert_equal maitresse.recordable.id, doublon.recordable.merged_into_id
    assert doublon.recordable.status_changed_at.present?

    assert_includes doublon.comments.map { |c| c.recordable.body.to_plain_text }.join(" "), "Fusionnée dans"
    assert_includes maitresse.comments.map { |c| c.recordable.body.to_plain_text }.join(" "), "a été fusionnée ici"

    assert doublon.events.exists?(action: "builder.merged")
    assert maitresse.events.exists?(action: "builder.merged")

    assert Notification.exists?(recipient: suiveur, kind: "builder_merge", recording: maitresse),
      "les abonnés de la doublon apprennent OÙ la suite se passe — jamais sur la page qu'ils quittent"
  end

  test "« Aussi demandé via » retrouve les doublons absorbées" do
    doublon = composer!(creator: @auteur, titre: "La doublon")
    maitresse = composer!(creator: @autre, titre: "La maîtresse")
    doublon.recordable.merge_into!(maitresse.recordable, by: @batisseur)

    assert_equal [ doublon.recordable.id ], maitresse.recordable.reload.duplicates.map(&:id)
  end

  # ── ISC-1152 — Les notes internes ne s'indexent pas ─────────────────────────

  test "la recherche ne remonte JAMAIS une demande par ses notes internes" do
    demande = composer!(creator: @auteur, titre: "Rien à voir avec un agrume")
    demande.recordable.update!(builder_notes: "<div>Voir avec Nova, mot-clé pamplemousse.</div>")

    assert_empty Recording.search("pamplemousse").where(id: demande.id),
      "une note interne qui fait remonter la demande dit son existence, ce qui suffit à la trahir"
    assert_not_empty Recording.search("agrume").where(id: demande.id),
      "le titre, lui, reste cherchable — la fermeture ne doit pas rétrécir la recherche"
  end

  test "un corps riche qui n'est pas `body` reste cherchable (la fermeture est ciblée)" do
    projet = Project.create!(hub: hubs(:wallonie), name: "Chantier de test", kind: "circle", creator: @auteur)
    liste = Recording.compose!(bucket: projet, creator: @auteur, recordable: Todolist.new, title: "Une liste")
    liste.recordable.update!(description: "<div>une grenadille rare</div>")

    assert_not_empty Recording.search("grenadille").where(id: liste.id),
      "restreindre la jointure à `body` aurait fermé la recherche de la moitié de la spine"
  end

  private

  def composer!(creator:, titre: "Une demande", kind: "bug")
    Recording.compose!(bucket: @projet, creator: creator,
                       recordable: BuilderRequest.new(kind: kind), title: titre)
  end
end
