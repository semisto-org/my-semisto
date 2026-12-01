require "test_helper"

# ISC-1156/1161 (#1184) — LE SUIVI, AU MODÈLE.
#
# Ce banc ne passe par AUCUN contrôleur, et c'est tout son intérêt : ce qu'il
# prouve est vrai de l'écran, de `PATCH /api/v1/builder/requests/:id/status` et
# de la console, parce que les trois franchissent la même porte
# (`BuilderRequest#transition!`). Une garde qui ne tiendrait que côté web serait
# une garde contournable par un jeton — règle spine #876.
class BuilderStatusTest < ActiveSupport::TestCase
  setup do
    @projet = Project.builder
    @auteur = users(:one)
    @votant = users(:two)
    @batisseur = User.create!(email_address: "batisseur-statut@example.com", password: "password",
                              first_name: "Bea", last_name: "Bâtisseuse")
    Membership.create!(user: @batisseur, hub: hubs(:wallonie), role: "member")
    InterfaceGrant.create!(user: @batisseur, interface: "builder", hub: nil)
  end

  # ── Le graphe ──────────────────────────────────────────────────────────────

  test "CHAQUE arête du graphe est franchissable" do
    BuilderRequest::TRANSITIONS.each do |depuis, cibles|
      cibles.each do |vers|
        demande = composer!(creator: @auteur)
        poser_le_statut!(demande.recordable, depuis)

        demande.recordable.transition!(to: vers, by: @batisseur, reason: raison_si_besoin(vers))

        assert_equal vers, demande.recordable.reload.status,
          "l'arête #{depuis} → #{vers} est déclarée permise et ne passe pas"
      end
    end
  end

  test "trois arêtes interdites butent, et la demande ne bouge pas" do
    # Trois refus qui disent trois choses : on ne travaille pas sur ce que
    # personne n'a regardé ; on ne reprend pas un chantier livré sans le dire ;
    # une demande absorbée n'a plus de vie propre.
    [ [ "new", "delivered" ], [ "delivered", "in_progress" ], [ "merged", "considering" ] ].each do |depuis, vers|
      demande = composer!(creator: @auteur)
      poser_le_statut!(demande.recordable, depuis)

      assert_raises(BuilderRequest::TransitionNotAllowed, "#{depuis} → #{vers} devrait être refusée") do
        demande.recordable.transition!(to: vers, by: @batisseur)
      end
      assert_equal depuis, demande.recordable.reload.status
    end
  end

  test "le message du refus porte from→to : l'API en fait deux champs" do
    demande = composer!(creator: @auteur)

    erreur = assert_raises(BuilderRequest::TransitionNotAllowed) do
      demande.recordable.transition!(to: "delivered", by: @batisseur)
    end
    assert_equal "new→delivered", erreur.message
  end

  test "sans le grant, personne ne fait avancer une demande — pas même son auteur" do
    demande = composer!(creator: @auteur)

    assert_raises(BuilderRequest::NotABuilder) { demande.recordable.transition!(to: "considering", by: @auteur) }
    assert_raises(BuilderRequest::NotABuilder) { demande.recordable.transition!(to: "considering", by: nil) }
    assert_equal "new", demande.recordable.reload.status
  end

  test "Nova porte le grant : elle passera la même porte en B5" do
    demande = composer!(creator: @auteur)

    demande.recordable.transition!(to: "considering", by: User.nova)
    assert_equal "considering", demande.recordable.reload.status
  end

  # ── Le refus motivé ────────────────────────────────────────────────────────

  test "« Refusé » exige une raison d'au moins 20 caractères" do
    demande = composer!(creator: @auteur)

    assert_raises(BuilderRequest::ReasonRequired) { demande.recordable.transition!(to: "declined", by: @batisseur) }
    assert_raises(BuilderRequest::ReasonRequired) do
      demande.recordable.transition!(to: "declined", by: @batisseur, reason: "pas possible")
    end
    assert_equal "new", demande.recordable.reload.status

    demande.recordable.transition!(to: "declined", by: @batisseur,
                                   reason: "Le calendrier vient d'une source externe qu'on ne maîtrise pas.")
    assert_equal "declined", demande.recordable.reload.status
    assert_includes demande.recordable.declined_reason, "source externe"
  end

  test "la longueur de la raison est aussi une VALIDATION : la console ne la contourne pas" do
    demande = composer!(creator: @auteur).recordable

    demande.status = "declined"
    demande.declined_reason = "non"
    assert_not demande.valid?,
      "la garde de `transition!` donne un refus nommé ; la validation ferme la porte de derrière"
    assert_includes demande.errors.details[:declined_reason].map { |d| d[:error] }, :too_short

    demande.declined_reason = "Une raison assez longue pour tenir debout toute seule."
    assert demande.valid?
  end

  test "`merged` est TERMINAL : aucune transition n'en sort" do
    assert_equal [], BuilderRequest::TRANSITIONS.fetch("merged")
    demande = composer!(creator: @auteur)
    poser_le_statut!(demande.recordable, "merged")

    BuilderRequest::STATUSES.each do |cible|
      assert_raises(BuilderRequest::TransitionNotAllowed, "merged → #{cible} devrait être refusée") do
        demande.recordable.transition!(to: cible, by: @batisseur, reason: raison_si_besoin(cible))
      end
    end
  end

  test "quitter « Refusé » EFFACE la raison" do
    demande = composer!(creator: @auteur)
    demande.recordable.transition!(to: "declined", by: @batisseur,
                                   reason: "On ne sait pas faire ça avec la source de données actuelle.")
    assert_not_nil demande.recordable.reload.declined_reason

    demande.recordable.transition!(to: "considering", by: @batisseur)
    assert_nil demande.recordable.reload.declined_reason,
      "une raison restée en base referait surface dans « Pourquoi pas » d'une demande qui n'est plus refusée"
  end

  # ── La livraison ───────────────────────────────────────────────────────────

  test "« Livré » pose delivered_at et la révision déployée" do
    demande = composer!(creator: @auteur)
    poser_le_statut!(demande.recordable, "in_progress")

    ancien = ENV["SOURCE_COMMIT"]
    ENV["SOURCE_COMMIT"] = "abc1234"
    begin
      demande.recordable.transition!(to: "delivered", by: @batisseur)
    ensure
      ENV["SOURCE_COMMIT"] = ancien
    end

    livree = demande.recordable.reload
    assert_not_nil livree.delivered_at
    assert_equal "abc1234", livree.delivered_revision
  end

  test "sans SOURCE_COMMIT la révision reste nulle — c'est le cas local, et il est attendu" do
    demande = composer!(creator: @auteur)
    poser_le_statut!(demande.recordable, "in_progress")

    ancien = ENV.delete("SOURCE_COMMIT")
    begin
      demande.recordable.transition!(to: "delivered", by: @batisseur)
    ensure
      ENV["SOURCE_COMMIT"] = ancien if ancien
    end

    assert_nil demande.recordable.reload.delivered_revision
  end

  # ── L'événement, la note, la frise ─────────────────────────────────────────

  test "une transition journalise from/to et pose status_changed_at" do
    demande = composer!(creator: @auteur)
    avant = demande.recordable.status_changed_at

    demande.recordable.transition!(to: "planned", by: @batisseur)

    event = demande.events.where(action: "builder.status_changed").last
    assert_not_nil event
    assert_equal @batisseur.id, event.actor_id
    assert_equal "new", event.details["from"]
    assert_equal "planned", event.details["to"]
    assert_not_equal avant, demande.recordable.reload.status_changed_at
  end

  test "la note part dans le FIL, signée, et commence par la pastille du statut" do
    demande = composer!(creator: @auteur)

    assert_difference -> { demande.comments.count }, 1 do
      demande.recordable.transition!(to: "planned", by: @batisseur,
                                     note: "On s'en occupe dans les prochaines semaines.")
    end

    commentaire = demande.comments.last
    assert_equal @batisseur.id, commentaire.creator_id
    corps = commentaire.recordable.body.to_s
    assert_includes corps, "Planifié"
    assert_includes corps, "prochaines semaines"
  end

  test "sans note, AUCUN commentaire n'est posé" do
    demande = composer!(creator: @auteur)

    assert_no_difference -> { demande.comments.count } do
      demande.recordable.transition!(to: "considering", by: @batisseur)
    end
  end

  test "status_history rend les pas dans l'ordre, et status_timeline y ajoute la réouverture" do
    demande = composer!(creator: @auteur)
    demande.recordable.transition!(to: "considering", by: @batisseur)
    demande.recordable.transition!(to: "planned", by: @batisseur)
    demande.recordable.transition!(to: "in_progress", by: @batisseur)
    demande.recordable.transition!(to: "delivered", by: @batisseur)
    demande.recordable.reject_resolution!(by: @auteur)

    assert_equal %w[considering planned in_progress delivered],
                 demande.recordable.status_history.map { |e| e.details["to"] }
    assert_equal %w[considering planned in_progress delivered considering],
                 demande.recordable.status_timeline.map { |e| e.details["to"] },
                 "la frise montre la réouverture ; le contrat d'API (status_history) ne la nomme pas"
  end

  test "le mot de LIVRAISON se retrouve par l'id que l'événement a gardé" do
    demande = composer!(creator: @auteur)
    poser_le_statut!(demande.recordable, "in_progress")
    demande.recordable.transition!(to: "delivered", by: @batisseur, note: "C'est en ligne depuis ce matin.")
    # Un second commentaire APRÈS la livraison : « le dernier commentaire » ne
    # serait plus le bon, l'id gardé dans l'événement l'est toujours.
    demande.comment!(creator: @auteur, body: "<div>Merci !</div>")

    mot = demande.recordable.delivery_comment
    assert_not_nil mot
    assert_includes mot.recordable.body.to_s, "en ligne depuis ce matin"
  end

  test "sans mot de livraison, delivery_comment ne va RIEN chercher ailleurs" do
    demande = composer!(creator: @auteur)
    poser_le_statut!(demande.recordable, "in_progress")
    demande.recordable.transition!(to: "delivered", by: @batisseur)
    demande.comment!(creator: @auteur, body: "<div>Un commentaire qui n'est pas le mot de livraison.</div>")

    assert_nil demande.recordable.delivery_comment,
      "à défaut de mot, le fil ne doit pas se faire passer pour l'annonce"
  end

  # ── ISC-1161 — « Résolu pour toi ? » ───────────────────────────────────────

  test "l'auteur confirme : la réponse est enregistrée et journalisée" do
    demande = livrer!

    demande.recordable.confirm_resolution!(by: @auteur)

    resolue = demande.recordable.reload
    assert_equal "confirmed", resolue.author_resolution
    assert_not_nil resolue.resolved_at
    assert_equal "delivered", resolue.status, "un « oui » ne rouvre rien"
    assert demande.events.exists?(action: "builder.resolved")
  end

  test "l'auteur refuse : le mot part dans le fil et la demande revient À l'étude" do
    demande = livrer!

    demande.recordable.reject_resolution!(by: @auteur, comment: "Ça marche sur desktop, pas sur mobile.")

    rejetee = demande.recordable.reload
    assert_equal "rejected", rejetee.author_resolution
    assert_equal "considering", rejetee.status
    assert_includes demande.comments.last.recordable.body.to_s, "pas sur mobile"
    assert demande.events.exists?(action: "builder.reopened"),
      "la réouverture par l'auteur a son PROPRE verbe : elle ne passe pas par la garde du grant"
  end

  test "la réouverture par l'auteur prévient les BÂTISSEURS, pas les abonnés" do
    demande = livrer!
    demande.subscribe!(@votant)

    assert_difference -> { Notification.where(kind: "builder_status", recipient: @batisseur).count }, 1 do
      assert_no_difference -> { Notification.where(kind: "builder_status", recipient: @votant).count } do
        demande.recordable.reject_resolution!(by: @auteur)
      end
    end
  end

  test "Nova est EXCLUE des destinataires de la réouverture" do
    demande = livrer!

    demande.recordable.reject_resolution!(by: @auteur)

    assert_equal 0, Notification.where(kind: "builder_status", recipient: User.nova).count,
      "Nova ne lit pas ses notifications : elle est réveillée par ses propres jobs (B5)"
  end

  test "l'auteur rouvre SANS le grant — c'est la seule arête qui le contourne" do
    demande = livrer!
    assert_not @auteur.builder?

    demande.recordable.reopen_by_author!(@auteur)

    assert_equal "considering", demande.recordable.reload.status
    # Et le contournement est BORNÉ : il ne rend aucune autre arête franchissable.
    assert_raises(BuilderRequest::NotABuilder) { demande.recordable.transition!(to: "planned", by: @auteur) }
  end

  test "personne d'autre que l'auteur ne répond — pas même un bâtisseur" do
    demande = livrer!

    assert_raises(BuilderRequest::NotTheAuthor) { demande.recordable.confirm_resolution!(by: @batisseur) }
    assert_raises(BuilderRequest::NotTheAuthor) { demande.recordable.reject_resolution!(by: @votant) }
    assert_nil demande.recordable.reload.author_resolution
  end

  test "on ne répond qu'à une demande LIVRÉE" do
    demande = composer!(creator: @auteur)

    assert_raises(BuilderRequest::TransitionNotAllowed) { demande.recordable.confirm_resolution!(by: @auteur) }
    assert_raises(BuilderRequest::NotTheAuthor) { demande.recordable.reopen_by_author!(@batisseur) }
  end

  test "la dernière réponse compte tant que la demande est livrée" do
    demande = livrer!

    demande.recordable.confirm_resolution!(by: @auteur)
    assert_equal "confirmed", demande.recordable.reload.author_resolution

    demande.recordable.reject_resolution!(by: @auteur)
    assert_equal "rejected", demande.recordable.reload.author_resolution
    assert_equal "considering", demande.recordable.reload.status
  end

  # ── ISC-1158 — qui peut quoi, vu du modèle ─────────────────────────────────

  test "allowed_transitions ne rend RIEN à un non-bâtisseur" do
    demande = composer!(creator: @auteur)

    assert_equal [], demande.recordable.allowed_transitions(@auteur)
    assert_equal [], demande.recordable.allowed_transitions(nil)
    assert_equal %w[considering planned declined], demande.recordable.allowed_transitions(@batisseur)
  end

  test "un bâtisseur édite TOUTE demande ; l'auteur seulement tant qu'elle est Nouveau" do
    demande = composer!(creator: @auteur)

    assert demande.recordable.editable_by?(@auteur)
    assert demande.recordable.editable_by?(@batisseur)

    demande.recordable.transition!(to: "considering", by: @batisseur)
    assert_not demande.recordable.reload.editable_by?(@auteur),
      "une demande lue et triée ne se réécrit plus : les autres se sont prononcés dessus"
    assert demande.recordable.editable_by?(@batisseur)
  end

  private

  def composer!(creator:, titre: "Une demande", kind: "bug")
    Recording.compose!(bucket: @projet, creator: creator,
                       recordable: BuilderRequest.new(kind: kind), title: titre)
  end

  # Pose un statut SANS passer par `transition!` : on teste une arête, pas le
  # chemin qui y mène. `update_columns` saute les validations — c'est le seul
  # moyen d'installer `declined` sans raison pour ensuite en sortir.
  def poser_le_statut!(demande, statut)
    raison = statut == "declined" ? "Une raison assez longue pour passer la garde." : nil
    demande.update_columns(status: statut, declined_reason: raison)
  end

  def raison_si_besoin(vers)
    vers == "declined" ? "Une raison assez longue pour passer la garde du modèle." : nil
  end

  def livrer!
    demande = composer!(creator: @auteur)
    poser_le_statut!(demande.recordable, "in_progress")
    demande.recordable.transition!(to: "delivered", by: @batisseur)
    demande
  end
end
